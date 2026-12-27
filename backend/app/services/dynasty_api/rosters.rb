module DynastyApi
  # Imports a school's roster from Dynasty API: players already on the roster get their ratings, height, weight, jersey
  # and NIL refreshed (and Dynasty API's player_key saved, which box scores, awards and the portal match
  # players by), and players the roster doesn't have yet are created. The school's team NIL is then recomputed from its
  # players, as with Dynasty Rewired. Same interface as DynastyRewired::Rosters: #schools, #refresh one school at a time.
  #
  # One call returns every FBS roster (~24 MB, kept on disk with its ETag by the Client, so each school's request costs
  # a 304), so a school at a time is cheap.
  #
  # Matching: by player_key, then (spots saved without one, e.g. everything imported from Dynasty Rewired) by full name.
  # Same-named teammates are told apart by jersey; anything still ambiguous is listed, never guessed.
  #
  # What the API gives:
  # - Position is EA's exact one (LT/MIKE/REDG/...), used for created players. Existing players' positions are never
  #   touched.
  # - Archetype uses the game's names ("Dual Threat", "Lurker"), the same ones the 2027 rosters were saved with, and is
  #   refreshed like the ratings (a position change in the game can change it).
  # - Class year: the tier plus `redshirted` gives ours exactly ("SO" + redshirted = "SO(RS)"; checked against all
  #   11,674 players of 2029). Existing players' class years are never touched.
  # - Dev traits are left out on purpose: the API has every school's, but StudentSeason is what the dynasty pages read,
  #   and in the game you only know your own players' (TeamDynastySync puts them on the linked team's planner players).
  # - Home state and hometown are saved on the Student (they never change), so they outlast his time on a roster: the
  #   API only has current players.
  # - Ratings come as names (`throwPower`); they're saved under EA's four-letter codes (RATING_CODES), the form the
  #   `ratings` column has always had, merged over what's there so codes this API lacks (LONG) are kept.
  class Rosters
    TIERS = DynastyRewired::Rosters::TIERS
    MAX_OVERALL_JUMP = DynastyRewired::Rosters::MAX_OVERALL_JUMP
    School = DynastyRewired::Rosters::School

    # Dynasty API rating name => the EA code the `ratings` column uses (StudentSeason::RATING_CODES).
    RATING_CODES = {
      "speed" => "PSPD", "acceleration" => "PACC", "agility" => "PAGI", "changeOfDirection" => "CODR",
      "strength" => "PSTR", "awareness" => "PAWR", "jumping" => "PJMP", "stamina" => "PSTA", "injury" => "PINJ",
      "toughness" => "PTGH", "carrying" => "PCAR", "ballCarrierVision" => "PBCV", "breakTackle" => "PBTK",
      "trucking" => "PLTR", "stiffArm" => "PLSA", "jukeMove" => "PLJM", "spinMove" => "PLSM", "catching" => "PCTH",
      "catchInTraffic" => "PLCI", "spectacularCatch" => "PLSC", "release" => "PLRL", "routeRunningShort" => "PRRS",
      "routeRunningMed" => "PRRM", "routeRunningDeep" => "PRRD", "kickReturn" => "PKRT", "throwPower" => "PTHP",
      "throwAccuracyShort" => "PTAS", "throwAccuracyMid" => "PTAM", "throwAccuracyDeep" => "PTAD",
      "throwOnTheRun" => "PTOR", "throwUnderPressure" => "PTUP", "playAction" => "PPLA", "breakSack" => "PBSK",
      "passBlock" => "PPBK", "passBlockPower" => "PPBP", "passBlockFinesse" => "PPBF", "runBlock" => "PRBK",
      "runBlockPower" => "PRBP", "runBlockFinesse" => "PRBF", "leadBlock" => "PLBK", "impactBlocking" => "PLIB",
      "tackle" => "PTAK", "hitPower" => "PLHT", "pursuit" => "PLPU", "playRecognition" => "PLPR",
      "blockShedding" => "PBSG", "powerMoves" => "PLPM", "finesseMoves" => "PFMS", "manCoverage" => "PLMC",
      "zoneCoverage" => "PLZC", "press" => "PLPE", "kickPower" => "PKPR", "kickAccuracy" => "PKAC"
    }.freeze

    # our column => how to read it from an API player
    COLUMNS = {
      overall: ->(p) { p["overall"] },
      archetype: ->(p) { p["archetype"].presence },
      speed: ->(p) { p.dig("ratings", "speed") },
      acceleration: ->(p) { p.dig("ratings", "acceleration") },
      agility: ->(p) { p.dig("ratings", "agility") },
      change_of_direction: ->(p) { p.dig("ratings", "changeOfDirection") },
      strength: ->(p) { p.dig("ratings", "strength") },
      awareness: ->(p) { p.dig("ratings", "awareness") },
      height_inches: ->(p) { p["height"] },
      weight_lbs: ->(p) { p["weight"] },
      jersey: ->(p) { p["jersey"] },
      nil_amount: ->(p) { p["nil_compensation"] },
      dynasty_api_player_key: ->(p) { p["player_key"]&.to_s }
    }.freeze

    def self.ratings(player)
      Array(player["ratings"]).filter_map { |name, value| [ RATING_CODES[name], value ] if RATING_CODES[name] && value.is_a?(Integer) }.to_h
    end

    # The Student columns this player's home fills; a blank from the API is left out, so it never erases a saved one.
    def self.home(player)
      { home_state: player["state"].presence, hometown: player["hometown"].to_s.strip.presence }.compact
    end

    def self.full_name(player)
      "#{player['first_name']} #{player['last_name']}".strip
    end

    def self.normalize(name)
      DynastyRewired::BoxScoreMapper.normalize(name)
    end

    def self.class_year(player)
      tier = player["class_year"]
      return unless TIERS.include?(tier)

      player["redshirted"] ? "#{tier}(RS)" : tier
    end

    def initialize(season, client: Client.new, colleges: DynastyRewired::CollegeLookup.new)
      @season = season
      @client = client
      @colleges = colleges
    end

    # Schools the API has a roster for that we have a college for: [{ name:, team_id:, college_season: }].
    def schools
      names = @client.standings["data"].to_h { |team| [ team["team_key"], team["name"] ] }
      players_by_team.keys.filter_map do |team_key|
        college = @colleges.find(names[team_key]) or next
        college_season = CollegeSeason.find_by(season: @season, college: college) or next

        { name: college.name, team_id: team_key, college_season: college_season }
      end.sort_by { |school| school[:name] }
    end

    # What importing every school (or just the colleges named in `only`) would change. Nothing is saved.
    def plan(only: nil)
      names = Array(only).map { |name| name.to_s.downcase } if only
      schools.filter_map { |school| plan_school(school) if names.nil? || names.include?(school[:name].downcase) }
    end

    def plan_school(school)
      school_plan(school[:college_season], school[:name], players_by_team[school[:team_id].to_i] || [])
    end

    # One school by name and the API's team key (as listed by #schools).
    def refresh(name:, team_id:, apply: false)
      college = @colleges.find(name) or raise ActiveRecord::RecordNotFound, "No college named #{name}"
      college_season = CollegeSeason.find_by!(season: @season, college: college)
      school = plan_school(name: college.name, team_id: team_id, college_season: college_season)
      self.class.commit([ school ]) if apply
      school
    end

    # Writes every planned update and creation in one transaction; returns how many players were written.
    def self.commit(schools)
      StudentSeason.transaction do
        schools.sum do |school|
          school.updates.each do |update|
            update[:student_season].update!(update[:changes])
            update[:student_season].student.update!(update[:home])
          end
          school.creates.each { |creation| create_player(school.college_season, creation) }
          school.college_season.refresh_nil_spend_from_players!
          school.updates.size + school.creates.size
        end
      end
    end

    def self.create_player(college_season, creation)
      player = creation[:player]
      student = creation[:student] || Student.create!(first_name: player["first_name"], last_name: player["last_name"])
      student.update!(home(player))
      student_season = student.student_seasons.find_or_initialize_by(college_season: college_season)
      student_season.assign_attributes(creation.slice(:position, :class_year))
      student_season.assign_attributes(COLUMNS.transform_values { |read| read.call(player) }.compact)
      student_season.ratings = ratings(player).presence
      student_season.save!
    end

    private

    def players_by_team
      @players_by_team ||= @client.rosters(@season.year).group_by { |player| player["team_key"].to_i }
    end

    def school_plan(college_season, name, players)
      school = School.new(college_season: college_season, name: name, updates: [], creates: [], unchanged: 0, skipped: [], missing: [])
      student_seasons = college_season.student_seasons.includes(:student).to_a
      by_key = student_seasons.select(&:dynasty_api_player_key).index_by(&:dynasty_api_player_key)

      unmatched = players.reject do |player|
        student_season = by_key.delete(player["player_key"].to_s)
        record(school, student_season, player) if student_season
        student_season
      end
      ours = student_seasons.reject(&:dynasty_api_player_key).group_by { |ss| self.class.normalize(ss.student.name) }
      theirs = unmatched.group_by { |player| self.class.normalize(self.class.full_name(player)) }

      theirs.each do |key, group|
        mine = ours[key] || []
        if mine.one? && group.one? then record(school, mine.first, group.first)
        elsif mine.empty? then group.each { |player| plan_creation(school, player) }
        elsif (pairs = pair_by_jersey(mine, group)) then pairs.each { |ss, player| record(school, ss, player) }
        else school.skipped << { name: self.class.full_name(group.first), reason: "several players share this name" }
        end
      end
      school.missing = (ours.keys - theirs.keys).map { |key| ours[key].first.student.name } + by_key.values.map { |ss| ss.student.name }
      school
    end

    # Same-named teammates, paired when each of theirs has exactly one of ours with the same jersey number.
    def pair_by_jersey(mine, players)
      return unless mine.size == players.size

      pairs = players.map do |player|
        matches = mine.select { |ss| ss.jersey.present? && ss.jersey == player["jersey"] }
        return unless matches.one?

        [ matches.first, player ]
      end
      pairs if pairs.map(&:first).uniq.size == pairs.size
    end

    def record(school, student_season, player)
      incoming = COLUMNS.transform_values { |read| read.call(player) }.compact
      ratings = self.class.ratings(player)
      incoming[:ratings] = (student_season.ratings || {}).merge(ratings) if ratings.any?
      changes = incoming.reject { |column, value| student_season[column] == value }
      home = self.class.home(player).reject { |column, value| student_season.student[column] == value }
      return school.unchanged += 1 if changes.empty? && home.empty?

      school.updates << { student_season: student_season, changes: changes, home: home }
    end

    def plan_creation(school, player)
      name = self.class.full_name(player)
      position = player["position"].presence
      class_year = self.class.class_year(player)
      return school.skipped << { name: name, reason: "unknown position" } unless position
      return school.skipped << { name: name, reason: "unknown class year #{player['class_year'].inspect}" } unless class_year

      returning = last_season_by_key(player)
      return school.skipped << { name: name, reason: "already on another roster this season" } if returning == :elsewhere

      returning = returning ? [ returning ] : last_season_matches(player)
      return school.skipped << { name: name, reason: "several players from last season fit" } if returning.many?

      previous = returning.first
      school.creates << { player: player, name: name, position: position, class_year: class_year,
                          student: previous&.student, from: previous&.college_season&.college&.name }
    end

    # Last season's record with this player's key (at any school: a transfer keeps it), :elsewhere when that student
    # is already on another roster this season, or nil.
    def last_season_by_key(player)
      previous = last_season_keys[player["player_key"].to_s] or return
      on_a_roster_this_season?(previous.student_id) ? :elsewhere : previous
    end

    def last_season_keys
      @last_season_keys ||= begin
        previous_season = @season.previous_season
        previous_season ? StudentSeason.joins(:college_season).where(college_seasons: { season_id: previous_season.id })
                                       .where.not(dynasty_api_player_key: nil)
                                       .includes(:student, college_season: :college)
                                       .index_by(&:dynasty_api_player_key) : {}
      end
    end

    # Last season's players saved without a key, league-wide, with this full name, a class year that legally leads to
    # this one, a similar overall, and not already on a roster this season (DynastyRewired::Rosters' rules).
    def last_season_matches(player)
      previous_season = @season.previous_season or return []
      name = self.class.normalize(self.class.full_name(player))

      StudentSeason.joins(:student, :college_season)
                   .where(college_seasons: { season_id: previous_season.id }, dynasty_api_player_key: nil)
                   .where("lower(students.last_name) = ?", player["last_name"].to_s.downcase)
                   .includes(:student, college_season: :college)
                   .select do |ss|
        self.class.normalize(ss.student.name) == name && legal_step?(ss.class_year, player["class_year"]) &&
          (ss.overall.nil? || player["overall"].nil? || (ss.overall - player["overall"]).abs <= MAX_OVERALL_JUMP) &&
          !on_a_roster_this_season?(ss.student_id)
      end
    end

    def legal_step?(previous_class_year, tier)
      previous = TIERS.index(previous_class_year.sub("(RS)", ""))
      current = TIERS.index(tier)
      return false unless previous && current

      current == previous + 1 || (current == previous && !previous_class_year.include?("(RS)"))
    end

    def on_a_roster_this_season?(student_id)
      StudentSeason.joins(:college_season).exists?(student_id: student_id, college_seasons: { season_id: @season.id })
    end
  end
end
