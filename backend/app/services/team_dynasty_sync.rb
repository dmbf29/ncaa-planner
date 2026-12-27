# Keeps a planner Team in step with the school it follows in a dynasty (team.dynasty + team.college).
#
# Every action is planned first (#plan, nothing saved) and then applied for the rows the user kept (#apply):
# - updates:  planner players also on the dynasty roster whose ratings, class year, etc. differ. A planner
#             recruit who now shows up on the roster (last year's class arriving) is also moved to rostered.
# - missing:  dynasty roster players the planner doesn't have yet; created as rostered players.
# - recruits: the school's signed recruits for the latest season the planner doesn't have yet; created as
#             signed recruits flagged Commited (the flag is what the squad board counts as a commit). One already on a
#             board as an unsigned target becomes that commit instead. Also run on its own for teams with auto_import_signed_recruits on, whenever a
#             SignedRecruit is saved (.import_signed_recruit).
# - seniors:  rostered SR/SR(RS) players, to mark graduated. Doesn't need a dynasty.
# - extras:   rostered players and recruits who are on neither the dynasty roster nor the current signing class
#             (portal targets who signed elsewhere, players who left); deleted outright, roster spot and all.
#
# Matching a dynasty player to a planner player: the remembered link (players.student_id /
# players.signed_recruit_id) first, then the name with punctuation and spacing ignored (Student.match_key). A
# match is remembered when something is applied, so a later rename on either side doesn't break it.
#
# Graduated and departed planner players are matched too, but never changed or re-created: the planner is often
# a step ahead of the dynasty (seniors graduated for next year while the dynasty's roster still has them).
class TeamDynastySync
  KINDS = %w[updates missing recruits seniors extras].freeze
  SENIOR_CLASS_YEARS = %w[SR SR(RS)].freeze

  # player attribute_values key => how to read it from a StudentSeason
  ATTRIBUTES = {
    "speed" => ->(ss) { ss.speed },
    "acceleration" => ->(ss) { ss.acceleration },
    "agility" => ->(ss) { ss.agility },
    "change_of_direction" => ->(ss) { ss.change_of_direction },
    "strength" => ->(ss) { ss.strength },
    "awareness" => ->(ss) { ss.awareness },
    "injury" => ->(ss) { ss.ratings&.dig("PINJ") },
    "stamina" => ->(ss) { ss.ratings&.dig("PSTA") },
    # The rest of what a board can show (defaultAttributeOptions in the frontend's squadPlayers.js), by the same names.
    **%w[catching release throw_power carrying pass_block run_block tackle pursuit play_recognition man_coverage
         zone_coverage press kick_power kick_accuracy].to_h do |name|
      code = StudentSeason::RATING_CODES.key(name)
      [ name, ->(ss) { ss.ratings&.dig(code) } ]
    end
  }.freeze

  # The squad board's Recruit/Commited status, which are flags. A player has at most one, and none once rostered.
  COMMIT_FLAG = "commited".freeze
  STATUS_FLAG_NAMES = RosterUpdates::CommitService::STATUS_FLAG_NAMES

  FIELDS = %w[class_year overall dev_trait archetype nil_amount height_inches weight_lbs].freeze

  # Dynasty Rewired's devTraitId, as EA numbers it.
  DEV_TRAITS = %w[normal impact star elite].freeze
  DEV_TRAIT_CACHE_TTL = 20.minutes

  # Adds a just-saved signed recruit to every team following that school with auto-import on. Safe to call
  # repeatedly: a recruit the team already has is skipped.
  def self.import_signed_recruit(recruit)
    college_season = recruit.college_season
    Team.where(dynasty_id: college_season.season.dynasty_id, college_id: college_season.college_id,
               auto_import_signed_recruits: true).find_each do |team|
      sync = new(team)
      next unless sync.recruit_college_season&.id == college_season.id # only the class being recruited now

      sync.apply("recruits", [ recruit.id ])
    end
  end

  def initialize(team)
    @team = team
  end

  # The season whose roster the team is compared against: the latest one that has a roster for the school.
  def roster_college_season
    return unless @team.dynasty_connected?

    @roster_college_season ||= CollegeSeason.joins(:season, :student_seasons)
                                            .where(college_id: @team.college_id, seasons: { dynasty_id: @team.dynasty_id })
                                            .order("seasons.year DESC").first
  end

  # Signed recruits come from the dynasty's latest season (the class signing now, arriving next season).
  def recruit_college_season
    return unless @team.dynasty_connected?

    @recruit_college_season ||= CollegeSeason.joins(:season)
                                             .where(college_id: @team.college_id, seasons: { dynasty_id: @team.dynasty_id })
                                             .order("seasons.year DESC").first
  end

  def plan
    {
      roster_season_year: roster_college_season&.season&.year,
      recruit_season_year: recruit_college_season&.season&.year,
      updates: planned_updates.map { |row| row.except(:student_season, :player, :assign) },
      missing: planned_missing.map { |row| row.except(:student_season) },
      recruits: planned_recruits.map { |row| row.except(:recruit, :player) },
      seniors: planned_seniors.map { |row| row.except(:player) },
      extras: planned_extras.map { |row| row.except(:player) },
      alumni_on_dynasty_roster: alumni_on_dynasty_roster
    }
  end

  # Applies the planned rows whose keys are given (all of them when keys is nil). Returns how many were applied.
  def apply(kind, keys = nil)
    raise ArgumentError, "Unknown sync kind #{kind.inspect}" unless KINDS.include?(kind.to_s)

    rows = send("planned_#{kind}")
    rows = rows.select { |row| Array(keys).map(&:to_s).include?(row[:key].to_s) } unless keys.nil?
    Player.transaction do
      rows.each { |row| send("apply_#{kind.to_s.singularize}", row) }
      fill_depth_charts(rows.filter_map { |row| row[:placed] }) if %w[missing updates].include?(kind.to_s)
    end
    rows.size
  end

  private

  # --- planning ---

  def roster
    @roster ||= roster_college_season ? roster_college_season.student_seasons.includes(:student).to_a : []
  end

  def planned_updates
    @planned_updates ||= roster.filter_map do |ss|
      player = match_student(ss)
      next unless player && active?(player)

      assign = incoming_fields(ss)
      changes = FIELDS.filter_map do |field|
        next if assign[field].nil? || assign[field] == player[field]

        { field: field, from: player[field], to: assign[field] }
      end
      ATTRIBUTES.each_key do |key|
        value = assign["attribute_values"][key]
        next if value.nil? || value == player.attribute_values[key]

        changes << { field: key, from: player.attribute_values[key], to: value }
      end
      changes << { field: "status", from: "recruit", to: "rostered" } if player.recruit?
      next if changes.empty?

      { key: player.id, player_id: player.id, name: player.name, board: player.position_board&.name,
        position: ss.position, changes: changes, player: player, student_season: ss, assign: assign }
    end
  end

  def planned_missing
    @planned_missing ||= roster.reject { |ss| match_student(ss) }.map do |ss|
      { key: "ss-#{ss.id}", name: ss.student.name, position: ss.position, class_year: ss.class_year,
        overall: ss.overall, board: board_meta(ss.position)&.dig(:board), student_season: ss }
    end.sort_by { |row| -row[:overall].to_i }
  end

  def planned_recruits
    @planned_recruits ||= begin
      recruits = recruit_college_season ? recruit_college_season.signed_recruits.order(:id).to_a : []
      recruits.filter_map do |recruit|
        target = match_recruit(recruit)
        next if target && !awaiting_signing?(target)

        { key: recruit.id, name: recruit.name, position: recruit.position, star_rating: recruit.star_rating,
          class_year: recruit.class_year, transfer: recruit.transfer, overall: recruit.overall,
          board: target ? target.position_board&.name : board_meta(recruit.position)&.dig(:board),
          on_board: target.present?, recruit: recruit, player: target }
      end
    end
  end

  def planned_seniors
    @planned_seniors ||= @team.players.rostered.where(class_year: SENIOR_CLASS_YEARS)
                              .includes(:position_board).order(overall: :desc).map do |player|
      { key: player.id, name: player.name, class_year: player.class_year, overall: player.overall,
        board: player.position_board&.name, player: player }
    end
  end

  # Needs a dynasty roster to compare against: with none recorded yet, every player would look like an extra.
  def planned_extras
    @planned_extras ||= begin
      if roster.empty?
        []
      else
        kept = roster.filter_map { |ss| match_student(ss)&.id }
        kept += recruit_college_season.signed_recruits.filter_map { |recruit| match_recruit(recruit)&.id }
        extras = players.select { |player| active?(player) && kept.exclude?(player.id) }
        landed = schools_by_name(extras)
        extras.sort_by { |player| [ player.recruit? ? 1 : 0, -player.overall.to_i ] }.map do |player|
          { key: player.id, name: player.name, status: player.status, signed: player.signed,
            class_year: player.class_year, overall: player.overall, board: player.position_board&.name,
            now_at: landed[Student.match_key(player.name)], player: player }
        end
      end
    end
  end

  # Where each of these players is on a roster this season, if anywhere ("Clemson"), so a portal target who
  # signed elsewhere is easy to tell from a name that just didn't match. Only a name that's on one roster counts.
  def schools_by_name(players)
    keys = players.to_h { |player| [ Student.match_key(player.name), player ] }
    last_names = players.map { |player| Student.split_full_name(player.name).last.downcase }.uniq
    StudentSeason.joins(:student, college_season: :college)
                 .where(college_seasons: { season_id: roster_college_season.season_id })
                 .where("lower(students.last_name) IN (?)", last_names)
                 .pluck("students.first_name", "students.last_name", "colleges.name")
                 .group_by { |first, last, _| Student.match_key("#{first} #{last}") }
                 .select { |key, rows| keys.key?(key) && rows.one? }
                 .transform_values { |rows| rows.first.last }
  end

  # Planner players already graduated/departed who are still on the dynasty roster — left alone, just reported.
  def alumni_on_dynasty_roster
    roster.filter_map { |ss| (player = match_student(ss)) && !active?(player) ? player.name : nil }.sort
  end

  def incoming_fields(ss)
    {
      "class_year" => ss.class_year.presence,
      "overall" => ss.overall,
      "dev_trait" => dev_trait_for(ss) || ss.dev_trait.presence,
      "archetype" => ss.archetype.presence,
      "nil_amount" => ss.nil_amount,
      "height_inches" => ss.height_inches,
      "weight_lbs" => ss.weight_lbs,
      "attribute_values" => ATTRIBUTES.transform_values { |read| read.call(ss) }.compact
    }
  end

  # --- applying ---

  def apply_update(row)
    player = row[:player]
    assign = row[:assign]
    FIELDS.each { |field| player[field] = assign[field] unless assign[field].nil? }
    player.attribute_values = (player.attribute_values || {}).merge(assign["attribute_values"])
    arriving = player.recruit?
    player.status = "rostered" if arriving
    player.student_id = row[:student_season].student_id
    player.position_board ||= board_for(row[:student_season].position)
    player.save!
    set_status_flag(player, nil) if arriving
    row[:placed] = player
  end

  def apply_missing(row)
    ss = row[:student_season]
    assign = incoming_fields(ss)
    player = @team.players.create!(
      assign.merge("name" => ss.student.name, "status" => "rostered", "student_id" => ss.student_id,
                   "position_board" => board_for(ss.position))
    )
    remember(player)
    row[:placed] = player
  end

  # Puts rostered players the sync just brought in (or moved onto a board) into their board's empty depth-chart
  # slots, best overall first. Only slot numbers up to the board's slots_count that nobody holds are filled, so a
  # hand-made depth chart is never reshuffled; players left over stay in the board's pool.
  def fill_depth_charts(placed)
    placed.select { |player| player.rostered? && player.position_board_id && player.roster_slot.nil? }
          .group_by(&:position_board).each do |board, players|
      taken = board.roster_slots.pluck(:slot_number)
      open = (1..board.slots_count.to_i).to_a - taken
      players.sort_by { |player| -player.overall.to_i }.zip(open).each do |player, number|
        break if number.nil?

        board.roster_slots.create!(player: player, slot_number: number)
      end
    end
  end

  def apply_recruit(row)
    recruit = row[:recruit]
    return sign_target(row[:player], recruit) if row[:player]

    player = @team.players.create!(
      name: recruit.name, status: "recruit", signed: true, star_rating: recruit.star_rating,
      class_year: recruit.class_year, overall: recruit.overall, nil_amount: recruit.nil_amount,
      signed_recruit_id: recruit.id, student_id: recruit.student_id, position_board: board_for(recruit.position),
      notes: recruit_note(recruit)
    )
    set_status_flag(player, COMMIT_FLAG)
    remember(player)
  end

  # A target already on a board has signed with the school. Only his signing is recorded; the board, notes and numbers
  # the user keeps on him stay as they are.
  def sign_target(player, recruit)
    player.update!(signed: true, signed_recruit_id: recruit.id, student_id: player.student_id || recruit.student_id)
    set_status_flag(player, COMMIT_FLAG)
    remember(player)
  end

  # Swaps the player's Recruit/Commited flag for the given one (nil just clears it); other flags are left alone.
  def set_status_flag(player, name)
    player.player_flags.joins(:flag).where(flags: { name: STATUS_FLAG_NAMES - [ name ] }).destroy_all
    flag = Flag.find_by(name: name) if name
    player.player_flags.find_or_create_by!(flag: flag) if flag
  end

  def apply_senior(row)
    player = row[:player]
    player.update!(status: "graduated")
    # Same as marking a player graduated on the squad board: an alumnus no longer holds a depth-chart spot.
    player.roster_slot&.destroy
  end

  # Same as deleting a player from the squad board.
  def apply_extra(row)
    player = row[:player]
    player.roster_slot&.destroy
    player.destroy!
  end

  def recruit_note(recruit)
    parts = [ "Signed by #{recruit.college_season.college.name}" ]
    parts << "portal transfer" if recruit.transfer
    parts << recruit.class_year if recruit.class_year.present?
    parts << recruit.state if recruit.state.present?
    parts << "##{recruit.national_rank} national" if recruit.national_rank
    parts << recruit.college_season.season.year.to_s
    parts.join(" · ")
  end

  # --- dev traits ---
  #
  # Dev traits come straight from the league sync's roster (LeagueSync: Dynasty API's player card, or Dynasty Rewired's
  # roster) for the linked school only, and are saved on planner players, never on StudentSeason: the dynasty pages read
  # StudentSeason, and every school's dev traits there would make scouting other teams too easy. (In the game you only
  # ever know your own players'.) With Dynasty Rewired the league has to have "Show dev traits" on in its league
  # settings, or the API leaves devTraitId out.

  def dev_trait_for(ss)
    traits = dev_traits
    id = LeagueSync.source == "dynasty_api" ? ss.dynasty_api_player_key : ss.dynasty_rewired_player_id
    traits[:by_id][id.to_s] || traits[:by_name][DynastyRewired::Rosters.normalize(ss.student.name)]
  end

  def dev_traits
    @dev_traits ||= fetch_dev_traits
  end

  def fetch_dev_traits
    college_season = roster_college_season or return { by_id: {}, by_name: {} }
    players = Rails.cache.fetch("team_dynasty_sync/dev_traits/#{LeagueSync.source}/#{college_season.id}", expires_in: DEV_TRAIT_CACHE_TTL) do
      next dynasty_api_dev_traits(college_season) if LeagueSync.source == "dynasty_api"

      roster_players(college_season).filter_map do |player|
        trait = DEV_TRAITS[player["devTraitId"]] if player["devTraitId"].is_a?(Integer)
        [ player["playerId"].to_s, DynastyRewired::Rosters.normalize(player["name"]), trait ] if trait
      end
    end
    by_name = players.group_by { |_, name, _| name }.select { |_, rows| rows.one? }.transform_values { |rows| rows.first.last }
    { by_id: players.to_h { |id, _, trait| [ id, trait ] }, by_name: by_name }
  rescue StandardError => e
    # No token, API down, school not captured: dev traits just aren't updated this time.
    Rails.logger.warn("TeamDynastySync: couldn't read dev traits for team #{@team.id}: #{e.class}: #{e.message}")
    { by_id: {}, by_name: {} }
  end

  # [[player_key, normalized name, trait]] for the school's players on Dynasty API's roster.
  def dynasty_api_dev_traits(college_season)
    rosters = DynastyApi::Rosters.new(college_season.season)
    school = rosters.schools.find { |row| row[:college_season].id == college_season.id } or return []

    DynastyApi::Client.new.rosters(college_season.season.year).filter_map do |player|
      trait = player["dev_trait"].to_s.downcase.presence_in(DEV_TRAITS)
      next unless trait && player["team_key"] == school[:team_id]

      [ player["player_key"].to_s, DynastyRewired::Rosters.normalize(DynastyApi::Rosters.full_name(player)), trait ]
    end
  end

  def roster_players(college_season)
    season = college_season.season
    school = DynastyRewired::Rosters.new(season).schools.find { |row| row[:college_season].id == college_season.id }
    return [] unless school

    DynastyRewired::Client.new.roster(season.year, school[:team_id])["players"]
  end

  # --- matching ---

  def players
    @players ||= @team.players.includes(:position_board).to_a
  end

  def remember(player)
    players << player unless players.include?(player)
    @by_student = @by_signed_recruit = @by_name = nil
  end

  def active?(player)
    player.recruit? || player.rostered?
  end

  # A target whose signing isn't recorded yet. Once it is, he's never touched again here, so a Commited flag the user
  # takes off stays off.
  def awaiting_signing?(player)
    player.recruit? && !player.signed
  end

  def by_student
    @by_student ||= players.select(&:student_id).group_by(&:student_id)
  end

  def by_signed_recruit
    @by_signed_recruit ||= players.select(&:signed_recruit_id).index_by(&:signed_recruit_id)
  end

  def by_name
    @by_name ||= players.group_by { |player| Student.match_key(player.name) }
  end

  # An active player wins over an alumnus with the same name.
  def pick(candidates)
    Array(candidates).find { |player| active?(player) } || Array(candidates).first
  end

  def match_student(ss)
    pick(by_student[ss.student_id]) || pick(unlinked(by_name[Student.match_key(ss.student.name)], ss.student_id))
  end

  def match_recruit(recruit)
    by_signed_recruit[recruit.id] ||
      (recruit.student_id && pick(by_student[recruit.student_id])) ||
      pick(by_name[Student.match_key(recruit.name)]) ||
      match_by_initial(recruit)
  end

  # Players already linked to a different dynasty person aren't name-matched to this one.
  def unlinked(candidates, student_id)
    Array(candidates).select { |player| player.student_id.nil? || player.student_id == student_id }
  end

  # A recruit read without a full first name ("J. Smith" or just "Smith"): same last name and first initial,
  # only when that's one planner player.
  def match_by_initial(recruit)
    return if recruit.first_name.to_s.delete(".").length > 1

    last = Student.match_key(recruit.last_name)
    initial = recruit.first_name.to_s.downcase[0]
    candidates = players.select do |player|
      first, last_name = Student.split_full_name(player.name)
      Student.match_key(last_name) == last && (initial.nil? || first.downcase.start_with?(initial))
    end
    candidates.one? ? candidates.first : nil
  end

  # --- boards ---

  def board_meta(position)
    PositionBoardMapping.resolve(PositionBoardMapping.canonical(position))
  end

  # The team's board for a dynasty position code (an exact board name first, then the usual mapping), created
  # in its squad when the team doesn't have one yet — same as the original roster import.
  def board_for(position)
    return if position.blank?

    boards = @team.position_boards.includes(:squad).to_a
    code = position.to_s.upcase
    exact = boards.find { |board| board.name.upcase == code }
    return exact if exact

    meta = board_meta(code) or return
    boards.find { |board| board.squad.name == meta[:squad] && board.name.upcase == meta[:board].upcase } ||
      @team.position_boards.create!(name: meta[:board], squad: @team.squads.find_or_create_by!(name: meta[:squad]))
  end
end
