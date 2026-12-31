# Recruits a planner team's school looks to be recruiting who aren't on the team yet, so the coach can add them to a
# board without hunting for each one on the Recruits page. Also the other way round: targets already on a board who
# have committed to another school.
#
# Dynasty API has no recruiting boards, so who's being recruited is inferred from the school's influence on him: it
# grew since the last saved week, or it's at least STRONG_INFLUENCE. Being on a recruit's top 5 says nothing by
# itself: UL Monroe was on about 190 lists in 2029, nearly all at a flat 50-75 that never moved, while this rule
# picked 30-36 recruits a week, all 20 on the coach's own board among them.
#
# The influence now comes from the live pool (LeagueSync.recruit_pool), the week before from RecruitSnapshot. The
# API's own "influence this week" can't be used: it always equals the total.
class RecruitSuggestions
  STRONG_INFLUENCE = 100 # same as the Recruits page (recruitUtils.js)
  COMMITTED_STAGES = [ 4, 5 ].freeze

  class NoBoard < StandardError; end

  def initialize(team)
    @team = team
  end

  def as_json(*)
    return { connected: false, suggestions: [], committed_elsewhere: [] } unless season

    { connected: true, season_year: season.year, college_name: @team.college.name,
      suggestions: suggestions, committed_elsewhere: committed_elsewhere }
  end

  # Best first: committed to the school, then the most influence.
  def suggestions
    return [] unless season

    @suggestions ||= begin
      on_team = active_players.map { |player| Student.match_key(player.name) }.to_set
      candidates = recruits.filter_map do |recruit|
        next if signed?(recruit) || committed_away?(recruit) || dismissed?(recruit) || on_team.include?(Student.match_key(recruit[:name]))

        influence = influence_on(recruit)
        [ recruit, influence ] if influence.positive?
      end
      gains = weekly_gains(candidates)
      wanted = candidates.select { |recruit, influence| influence >= STRONG_INFLUENCE || gains[recruit[:prospect_key]].to_i.positive? }
      wanted.sort_by { |recruit, influence| [ committed?(recruit) ? 0 : 1, -influence ] }
            .map { |recruit, influence| row(recruit, influence, gains[recruit[:prospect_key]]) }
    end
  end

  # Unsigned targets on a board who are committed to or signed with another school. A name two recruits share is left
  # out, and so is a target whose class says he isn't this recruit (a portal player with the same name).
  def committed_elsewhere
    return [] unless season

    by_name = recruits.group_by { |recruit| Student.match_key(recruit[:name]) }
    active_players.select { |player| player.recruit? && !player.signed }.filter_map do |player|
      recruit = by_name[Student.match_key(player.name)]&.then { |found| found.first if found.one? }
      next unless recruit && committed_away?(recruit)
      next if player.class_year.present? && player.class_year != recruit[:class_year]

      status = status_of(recruit)
      { player_id: player.id, name: player.name, position: recruit[:position], stars: recruit[:stars],
        board: player.position_board&.name, status: status[:label], school: our_name(status[:school]) }
    end
  end

  # Adds suggested recruits to the team's boards: { prospect_key => position_board_id }. Someone no longer suggested
  # (already added in another tab) is skipped. All are added or none. Returns how many were added.
  def add(boards_by_key)
    by_key = recruits.index_by { |recruit| recruit[:prospect_key].to_s }
    chosen = suggestions.select { |suggestion| boards_by_key.key?(suggestion[:prospect_key].to_s) }
    Player.transaction do
      chosen.each do |suggestion|
        recruit = by_key.fetch(suggestion[:prospect_key].to_s)
        board = @team.position_boards.find_by(id: boards_by_key[suggestion[:prospect_key].to_s]) or
          raise NoBoard, "Pick a board for #{recruit[:name]} first."
        @team.players.create!(
          name: recruit[:name], status: "recruit", position_board: board, star_rating: recruit[:stars].presence,
          class_year: recruit[:class_year], archetype: recruit[:archetype], nil_amount: recruit[:desired_nil],
          height_inches: recruit[:height_inches], weight_lbs: recruit[:weight_lbs], notes: note(recruit)
        )
      end
    end
    chosen.size
  end

  # Stops suggesting a recruit, or brings him back.
  def dismiss(prospect_key, dismissed: true)
    return unless season

    entry = dismissal_key(prospect_key)
    @team.with_lock do
      kept = @team.dismissed_prospects - [ entry ]
      @team.update!(dismissed_prospects: dismissed ? kept + [ entry ] : kept)
    end
  end

  private

  # The class being recruited: the dynasty's latest season, once recruit interest has been saved for it. No saved
  # weeks also means the league sync doesn't cover this dynasty, whose recruits the pool would then get wrong.
  def season
    return @season if defined?(@season)

    latest = TeamDynastySync.new(@team).recruit_college_season&.season
    @season = latest if latest && RecruitSnapshot.exists?(season: latest)
  end

  def pool
    @pool ||= LeagueSync.recruit_pool(season)
  end

  # Kept here because the pool unpacks its whole cached copy (~4,100 recruits) on every call.
  def recruits
    @recruits ||= pool.all
  end

  def statuses
    @statuses ||= pool.statuses
  end

  def active_players
    @active_players ||= @team.players.where(status: %w[recruit rostered]).includes(:position_board).to_a
  end

  # --- the recruit and the school ---

  def college_for(api_name)
    @lookup ||= DynastyRewired::CollegeLookup.new
    @colleges ||= Hash.new { |found, name| found[name] = @lookup.find(name) }
    @colleges[api_name]
  end

  def our_name(api_name)
    college_for(api_name)&.name || api_name
  end

  def ours?(api_name)
    api_name.present? && college_for(api_name)&.id == @team.college_id
  end

  def influence_on(recruit)
    recruit[:top_schools].find { |school| ours?(school[:name]) }&.dig(:influence).to_i
  end

  def status_of(recruit)
    statuses[recruit[:rank]] || {}
  end

  def signed?(recruit)
    status_of(recruit)[:stage] == DynastyRewired::RecruitPool::SIGNED_STAGE
  end

  def committed?(recruit)
    COMMITTED_STAGES.include?(status_of(recruit)[:stage])
  end

  def committed_away?(recruit)
    (committed?(recruit) || signed?(recruit)) && !ours?(status_of(recruit)[:school])
  end

  def dismissal_key(prospect_key)
    "#{season.year}:#{prospect_key}"
  end

  def dismissed?(recruit)
    @team.dismissed_prospects.include?(dismissal_key(recruit[:prospect_key]))
  end

  # prospect_key => how much the school's influence moved since the week before; nil when it wasn't on his list then.
  # The live pool is usually the same as the last saved week, so the comparison is then with the one before it.
  def weekly_gains(candidates)
    periods = RecruitSnapshot.where(season: season).distinct.order(dynasty_api_period_id: :desc).limit(2).pluck(:dynasty_api_period_id)
    saved = RecruitSnapshot.where(season: season, dynasty_api_period_id: periods, prospect_key: candidates.map { |recruit, _| recruit[:prospect_key] })
                           .pluck(:prospect_key, :dynasty_api_period_id, :top_schools)
                           .to_h { |key, period, schools| [ [ key, period ], schools.find { |s| s["college_id"] == @team.college_id }&.dig("influence").to_i ] }
    candidates.to_h do |recruit, now|
      last, before = periods.map { |period| saved[[ recruit[:prospect_key], period ]] }
      previous = last == now ? before : last
      [ recruit[:prospect_key], (now - previous if previous&.positive?) ]
    end
  end

  # --- boards ---

  def row(recruit, influence, gain)
    status = status_of(recruit)
    board = board_for(recruit)
    recruit_counts[board.id] += 1 if board # so several athletes added together spread out
    {
      prospect_key: recruit[:prospect_key], name: recruit[:name], position: recruit[:position], archetype: recruit[:archetype],
      stars: recruit[:stars], rank: recruit[:rank], class_year: recruit[:class_year], height_inches: recruit[:height_inches],
      weight_lbs: recruit[:weight_lbs], dealbreaker: recruit[:dealbreaker].presence, influence: influence, gain: gain,
      list_place: recruit[:top_schools].index { |school| ours?(school[:name]) } + 1,
      status: status[:label], committed_to_us: committed?(recruit), position_board_id: board&.id
    }
  end

  # The board he'd go on, nil when the team has none for his position. Of the boards an athlete fits equally (any spot
  # on the line, either end), the one with the fewest recruits.
  def board_for(recruit)
    positions = recruit[:position] == "ATH" ? athlete_position.call(recruit) : [ recruit[:position] ]
    positions.filter_map { |position| board_named(position) }.uniq.min_by.with_index { |board, index| [ recruit_counts[board.id], index ] }
  end

  def board_named(position)
    @boards ||= @team.position_boards.to_a
    meta = PositionBoardMapping.resolve(PositionBoardMapping.canonical(position))
    [ position, meta&.dig(:board) ].compact.each do |name|
      board = @boards.find { |candidate| candidate.name.strip.casecmp?(name) }
      return board if board
    end
    nil
  end

  def recruit_counts
    @recruit_counts ||= Hash.new(0).merge(active_players.select(&:recruit?).group_by(&:position_board_id).transform_values(&:size))
  end

  def athlete_position
    @athlete_position ||= AthletePosition.new(recruits)
  end

  # What the planner has no field for; the same line the Recruits page's Add to Board writes (AddRecruitModal.jsx).
  def note(recruit)
    [
      "##{recruit[:rank]} national",
      ("##{recruit[:position_rank]} #{recruit[:position]}" if recruit[:position_rank]),
      [ recruit[:hometown], recruit[:state] ].compact_blank.join(", ").presence,
      ("#{recruit[:pipeline]} pipeline" if recruit[:pipeline].present?),
      ("Dealbreaker: #{recruit[:dealbreaker]}" if recruit[:dealbreaker].present?)
    ].compact.join(" · ")
  end
end
