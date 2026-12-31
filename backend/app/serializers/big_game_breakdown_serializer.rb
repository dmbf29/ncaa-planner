# "Big Game Breakdown": the midweek preview episode for the coming week's
# games involving our coached teams. Every game gets a house line (see
# BigGameBreakdown::LineMaker), the stakes and history, a film room (position
# matchups and injuries), a quarterback duel, and one bet per host (see
# BigGameBreakdown::PickLocker). Games are ordered from the most lopsided to
# the closest, so the show builds to the best game.
#
# Requesting a week the first time locks that week's lines and picks; later
# requests return the same ones. Games elsewhere are only mentioned where
# they bear on one of ours (the conference race, the poll neighbors), and
# only from the point in the season where that starts to matter.
class BigGameBreakdownSerializer
  # Standings and poll ripple effects stay out of the show until the races
  # have taken shape.
  MIN_WEEK_FOR_STANDINGS_STAKES = 8

  STANDINGS_TABLE_SIZE = 6
  RIPPLE_GAME_LIMIT = 4
  POLL_NEIGHBOR_RANGE = 3
  RECENT_RESULT_COUNT = 3

  # `exclude_game_ids:` drops games an earlier episode already previewed.
  # `allow_played_picks: true` still gives a game that has already been played its bets, for episodes written as if
  # it hadn't happened (everything else here already stops at the week before this one).
  # `lock: false` is a read-only preview: games, lines and any picks already
  # locked, but nothing gets locked by asking (see ExportPage's preview table).
  def initialize(season, week_number, lock: true, allow_played_picks: false, exclude_game_ids: [])
    @season = season
    @week_number = week_number
    @lock = lock
    @allow_played_picks = allow_played_picks
    @exclude_game_ids = exclude_game_ids
    @line_maker = BigGameBreakdown::LineMaker.new(season)
    @pick_locker = BigGameBreakdown::PickLocker.new
    @scorecard = BigGameBreakdown::Scorecard.new(season)
    @schedule = PodcastSchedule.new(season)
  end

  def as_json
    week = @season.weeks.find_by(number: @week_number)
    return { focus: { instructions: "No Week #{@week_number} exists for this season." }, games: [] } unless week

    @week = week
    games = ordered_games.map { |entry| game_json(*entry) }

    {
      focus: focus_json(games),
      podcast_date: podcast_date_json,
      season: { id: @season.id, year: @season.year, dynasty: @season.dynasty.name },
      hosts: PodcastShow.host_first_names,
      week: { id: week.id, number: week.number, name: week.name },
      postseason: postseason?,
      poll_week_number: poll_week&.number,
      games: games,
      bracket: bracket_json,
      also_on: also_on_json,
      pick_ledger: pick_ledger_json
    }
  end

  private

  def focus_json(games)
    return { instructions: "None of our coached teams has a game scheduled in Week #{@week_number}." } if games.empty?

    scope = postseason? ? "College Football Playoff game and bowl game involving our coached teams" : "game involving our coached teams"
    {
      instructions: "Preview this week's #{games.size} #{scope}#{'s' if games.size != 1}. " \
                    "Games are listed from the most lopsided to the closest; the show builds to the last one. " \
                    "Every game closes with each host's single bet."
    }
  end

  def podcast_date_json
    date = @schedule.preview_date(@week_number)
    review_date = @schedule.review_date(@week_number)
    return nil unless date

    { date: date.iso8601, review_date: review_date&.iso8601, week_number: @week_number, position: "before" }
  end

  # ---- data loading --------------------------------------------------------

  def coached_college_seasons
    @coached_college_seasons ||= @season.college_seasons.where.not(coach_id: nil).includes(:college, :coach).to_a
  end

  def coached_college_ids
    @coached_college_ids ||= coached_college_seasons.map(&:college_id).to_set
  end

  def college_seasons_by_college_id
    @college_seasons_by_college_id ||= @season.college_seasons.includes(:college, :coach).index_by(&:college_id)
  end

  def all_games
    @all_games ||= Game.where(week_id: @season.week_ids)
                       .includes(:home_college, :away_college, :college_game_stats, :week)
                       .to_a
  end

  def week_games
    all_games.select { |game| game.week_id == @week.id }
  end

  def our_week_games
    week_games.select { |game| coached_college_ids.include?(game.home_college_id) || coached_college_ids.include?(game.away_college_id) }
  end

  # A bowl / College Football Playoff week: the hosts bet on every CFP game, not just our teams'. Their other
  # (non-CFP, not ours) bowl games get no bets, no segment and no heads-up. Anywhere else: our games only.
  def postseason?
    @week.post_season
  end

  # `exclude_game_ids`: games an earlier episode already previewed, which are not previewed again.
  def previewed_games
    candidates = if postseason?
      ours = our_week_games.map(&:id)
      week_games.select { |game| ours.include?(game.id) || game.cfp_round.present? }
    else
      our_week_games
    end
    candidates.reject { |game| @exclude_game_ids.include?(game.id) }
  end

  # [[game, lines, picks], ...], most lopsided first (and the closest game
  # last), except that a game between two of our coaches (the Rivals
  # Showdown) is the marquee and always goes last. Lines and picks come from the locked picks once they exist, so a
  # re-run after a roster update still shows what was actually bet.
  def ordered_games
    previewed_games.map do |game|
      lines = @line_maker.call(game, @week.number)
      picks = @lock ? @pick_locker.call(game, lines, allow_played: @allow_played_picks) : @pick_locker.existing(game)
      lines = locked_lines(lines, picks)
      [ game, lines, picks ]
    end.sort_by { |game, lines, _picks| [ both_coached?(game) ? 1 : 0, -lines[:spread].abs, game.id ] }
  end

  def locked_lines(lines, picks)
    return lines if picks.empty?

    spread = picks.first.spread_line.to_f
    lines.merge(spread: spread, total: picks.first.total_line.to_f, favorite: spread.negative? ? "home" : "away")
  end

  # ---- per-game ---------------------------------------------------------------

  def game_json(game, lines, picks)
    {
      id: game.id,
      bowl_name: game.bowl_name,
      cfp_round: game.cfp_round,
      cfp: cfp_game_json(game),
      postseason: game.week.post_season,
      neutral_site: neutral_site?(game),
      championship_conference: game.week.conference_championship ? conference_of(game.home_college_id) : nil,
      time: game.time&.iso8601,
      conference_game: conference_game?(game),
      both_user_coached: both_coached?(game),
      home: team_json(game.home_college_id),
      away: team_json(game.away_college_id),
      broadcast: broadcast_text(game),
      line: line_json(game, lines),
      stakes: stakes_json(game),
      film_room: film_room_json(game),
      quarterback_duel: { home: quarterback_json(game.home_college_id), away: quarterback_json(game.away_college_id) },
      picks_locked: picks.any?,
      picks: picks.map { |pick| pick_json(pick, game) }
    }
  end

  # ---- the playoff bracket ------------------------------------------------------

  def bracket
    @bracket ||= CfpBracket.new(@season, before_week: @week_number)
  end

  # A playoff game's seeds and where its winner goes next, so hosts never work the bracket out for themselves.
  def cfp_game_json(game)
    return nil unless game.cfp_round.present? && bracket.available?

    {
      round: game.cfp_round,
      round_name: bracket.round_name(game.cfp_round),
      home_seed: bracket.seed_of(game.home_college_id),
      away_seed: bracket.seed_of(game.away_college_id),
      next: bracket.next_for(game)&.then { |n| n.merge(round_name: bracket.round_name(n[:round])) }
    }
  end

  # Who's still alive, and the round in which any two of our coached teams still in the field could meet (with their
  # earlier meetings this season), during the playoff weeks.
  def bracket_json
    return nil unless postseason? && bracket.available?

    alive = bracket.alive_ids
    ours = alive.select { |id| coached_college_ids.include?(id) }
    {
      alive: alive.map { |id| { seed: bracket.seed_of(id), name: bracket.name(id), ours: coached_college_ids.include?(id) } },
      our_paths: ours.combination(2).map do |a, b|
        round = bracket.meeting_round(a, b)
        { teams: [ bracket.name(a), bracket.name(b) ], round: round, round_name: bracket.round_name(round),
          earlier_meetings: bracket.earlier_meetings(a, b) }
      end
    }
  end

  # Only the regular season and the CFP first round have a real home team. Conference championships, bowls and
  # every later CFP round are played at a neutral site, where "home" is just the listing order.
  def neutral_site?(game)
    game.week.conference_championship || (game.week.post_season && game.cfp_round != "first_round")
  end

  # `team`, `number` and `favorite` are what a host says out loud ("Kansas
  # State plus eleven and a half"): the backed team (spread bets only), the
  # points on the line, and whether that team is laying the points.
  def pick_json(pick, game)
    {
      host: pick.host, market: pick.market, side: pick.side, bet: pick.description,
      team: pick_team(pick, game),
      number: (pick.market == "total" ? pick.total_line : pick.spread_line.abs).to_f,
      favorite: pick_favorite?(pick)
    }
  end

  def pick_team(pick, game)
    return nil unless pick.market == "spread"

    (pick.side == "home" ? game.home_college : game.away_college).name
  end

  # nil for a total; for a spread, true when the backed side is the favorite
  # (the home line is negative when home is favored).
  def pick_favorite?(pick)
    return nil unless pick.market == "spread"

    pick.side == "home" ? pick.spread_line.negative? : pick.spread_line.positive?
  end

  # Where the game is on, from who's playing: anything not on a Saturday is
  # ESPN; otherwise one ranked team is ESPN, two unranked teams stream on the
  # home team's conference network, and a ranked-vs-ranked game goes to the
  # network that has the home team's conference (see RANKED_MATCHUP_NETWORKS).
  # A game with no kickoff time on file is treated as a Saturday game.
  def broadcast_text(game)
    ranked = [ game.home_college_id, game.away_college_id ].count { |id| ranking_for(id).present? }
    saturday = game.time.nil? || game.time.in_time_zone(PodcastShow::TIME_ZONE).saturday?
    home_conference = conference_of(game.home_college_id)

    if !saturday || ranked == 1 then "showing on ESPN"
    elsif ranked == 2 then "showing on #{RANKED_MATCHUP_NETWORKS.fetch(home_conference, DEFAULT_RANKED_MATCHUP_NETWORK)}"
    else "streaming on #{streaming_network(home_conference)}"
    end
  end

  # Ranked-vs-ranked games, by the home team's conference; every other
  # conference (and independents) is FOX.
  RANKED_MATCHUP_NETWORKS = { "SEC" => "ABC", "Sun Belt" => "ABC", "Big Ten" => "CBS", "Big 12" => "NBC" }.freeze
  DEFAULT_RANKED_MATCHUP_NETWORK = "FOX".freeze

  # "the Sun Belt Network"; ESPN+ for a home team with no conference network
  # (an FCS or independent program, or no conference on file).
  NO_CONFERENCE_NETWORK = [ "FCS", "Independent" ].freeze

  def streaming_network(conference)
    return "ESPN+" if conference.blank? || NO_CONFERENCE_NETWORK.include?(conference)

    "the #{conference} Network"
  end

  def both_coached?(game)
    coached_college_ids.include?(game.home_college_id) && coached_college_ids.include?(game.away_college_id)
  end

  # Bowls and playoff games never count as conference games, even between two teams from the same league (a Big Ten
  # rematch in the Rose Bowl).
  def conference_game?(game)
    return false if game.week.post_season

    home = conference_of(game.home_college_id)
    home.present? && home == conference_of(game.away_college_id)
  end

  def conference_of(college_id)
    college_seasons_by_college_id[college_id]&.conference
  end

  def line_json(game, lines)
    favorite_home = lines[:favorite] == "home"
    {
      favorite: (favorite_home ? game.home_college : game.away_college).name,
      favorite_is_home: favorite_home,
      underdog: (favorite_home ? game.away_college : game.home_college).name,
      spread: lines[:spread].abs,
      total: lines[:total],
      home_win_probability: lines[:home_win_probability],
      form: form_json(game, lines)
    }
  end

  # How each team's results compare with what its roster predicted (points
  # per game above or below), once it has played. Only reported where it's
  # big enough to explain a line, so the hosts can say why the number moved.
  def form_json(game, lines)
    form = lines[:form]
    {
      home: team_form(game.home_college.name, form[:home]),
      away: team_form(game.away_college.name, form[:away]),
      spread_moved_by: form[:adjustment],
      earlier_meetings_between_coaches: form[:head_to_head]
    }
  end

  def team_form(name, form)
    return nil if form[:average].nil? && form[:carryover].nil?

    { team: name, games: form[:games], points_vs_roster: form[:average], coach_carryover: form[:carryover] }
  end

  # ---- teams -------------------------------------------------------------------

  def team_json(college_id)
    college_season = college_seasons_by_college_id[college_id]
    results = results_for(college_id)

    {
      college: { id: college_id, name: college_season.college.name, conference: college_season.conference },
      user_coached: coached_college_ids.include?(college_id),
      coach: college_season.coach && { name: college_season.coach.name },
      new_conference_from: new_conference_from(college_season),
      previous_season: previous_season_json(college_id),
      record: record_json(results),
      conference_record: postseason? ? nil : record_json(results.select { |result| result[:conference_game] }),
      ranking: postseason? ? nil : ranking_for(college_id),
      ratings: { overall: college_season.overall, offense: college_season.offense, defense: college_season.defense },
      streak: streak_json(results),
      recent_results: results.last(RECENT_RESULT_COUNT).map { |result| result.except(:game_id) },
      scoring: scoring_json(results),
      last_game: last_game_json(college_season, results.last),
      national_ranks: national_ranks_json(college_season),
      injuries: injuries_json(college_season),
      heisman_candidates: heisman_candidates_for(college_id),
      key_players: key_players_json(college_season)
    }
  end

  # Every game this team already played this season (Week 0 included), oldest first.
  def results_for(college_id)
    @results_for ||= {}
    @results_for[college_id] ||= all_games.filter_map { |game| result_for(game, college_id) }
                                          .sort_by { |result| result[:week_number] }
  end

  def result_for(game, college_id)
    return nil unless game.week.number < @week.number
    return nil unless game.home_college_id == college_id || game.away_college_id == college_id

    home = game.home_college_id == college_id
    team_stat = game.college_game_stats.find { |stat| stat.college_id == college_id }
    opponent_id = home ? game.away_college_id : game.home_college_id
    opponent_stat = game.college_game_stats.find { |stat| stat.college_id == opponent_id }
    return nil unless team_stat&.final_score && opponent_stat&.final_score

    {
      game_id: game.id,
      week_number: game.week.number,
      opponent: (home ? game.away_college : game.home_college).name,
      home: home,
      neutral_site: game.neutral_site?,
      team_score: team_stat.final_score,
      opponent_score: opponent_stat.final_score,
      won: team_stat.final_score > opponent_stat.final_score,
      conference_game: conference_game?(game)
    }
  end

  def record_json(results)
    { wins: results.count { |result| result[:won] }, losses: results.count { |result| !result[:won] } }
  end

  # "W3" / "L2": the run of identical results ending at the latest game.
  def streak_json(results)
    return nil if results.empty?

    latest = results.last[:won]
    length = results.reverse.take_while { |result| result[:won] == latest }.size
    { kind: latest ? "W" : "L", length: length }
  end

  def scoring_json(results)
    return nil if results.empty?

    {
      games: results.size,
      points_per_game: (results.sum { |result| result[:team_score] }.to_f / results.size).round(1),
      points_allowed_per_game: (results.sum { |result| result[:opponent_score] }.to_f / results.size).round(1)
    }
  end

  def ranking_for(college_id)
    @rankings ||= poll_week ? poll_week.college_week_rankings.index_by(&:college_id) : {}
    @rankings[college_id]&.ranking
  end

  # The poll entering this week, or the latest earlier one on file when this
  # week's hasn't been entered yet (e.g. only the preseason poll exists
  # before Week 1).
  def poll_week
    return @poll_week if defined?(@poll_week)

    @poll_week = @season.weeks.where("number <= ?", @week.number).order(number: :desc)
                        .find { |week| week.college_week_rankings.exists? }
  end

  # Last season's record and scoring, from the season totals stored on its
  # CollegeSeason (the game log only covers a fraction of other teams'
  # games). nil until the dynasty has a prior season.
  def previous_season_json(college_id)
    previous = previous_college_seasons[college_id]
    return nil unless previous && previous.wins && previous.losses

    games = previous.wins + previous.losses
    {
      year: @season.previous_season.year,
      conference: previous.conference,
      wins: previous.wins,
      losses: previous.losses,
      conference_wins: previous.conference_wins,
      conference_losses: previous.conference_losses,
      points_per_game: previous.points_for && games.positive? ? (previous.points_for.to_f / games).round(1) : nil,
      points_allowed_per_game: previous.points_against && games.positive? ? (previous.points_against.to_f / games).round(1) : nil
    }
  end

  # The conference a team left to join its current one, or nil when it didn't
  # move (or there's no prior season to tell). Last season's records were
  # earned in that old league.
  def new_conference_from(college_season)
    from = previous_college_seasons[college_season.college_id]&.conference
    from if from.present? && college_season.conference.present? && from != college_season.conference
  end

  def previous_college_seasons
    @previous_college_seasons ||= @season.previous_season&.college_seasons&.index_by(&:college_id) || {}
  end

  # ---- stakes -----------------------------------------------------------------

  def stakes_json(game)
    meetings = previous_meetings(game.home_college_id, game.away_college_id)

    {
      conference_game: conference_game?(game),
      conference: conference_game?(game) ? conference_of(game.home_college_id) : nil,
      ranked_matchup: !postseason? && ranking_for(game.home_college_id).present? && ranking_for(game.away_college_id).present?,
      previous_meetings: meetings,
      series: series_json(game, meetings),
      conference_race: standings_stakes? && conference_game?(game) ? conference_race_json(game) : nil,
      elsewhere: standings_stakes? ? elsewhere_json(game) : []
    }
  end

  def standings_stakes?
    !postseason? && !@week.conference_championship && @week.number >= MIN_WEEK_FOR_STANDINGS_STAKES
  end

  # Every earlier meeting between the two programs, in this dynasty's
  # seasons, oldest first (empty until the dynasty has history).
  def previous_meetings(college_id_a, college_id_b)
    season_ids = @season.dynasty.seasons.where("year <= ?", @season.year).pluck(:id)
    games = Game.where(week_id: Week.where(season_id: season_ids).select(:id))
                .where("(home_college_id = :a AND away_college_id = :b) OR (home_college_id = :b AND away_college_id = :a)",
                       a: college_id_a, b: college_id_b)
                .includes(:home_college, :away_college, :college_game_stats, week: :season)

    games.filter_map { |game| meeting_json(game) }
         .reject { |meeting| meeting[:year] == @season.year && meeting[:week_number] >= @week.number }
         .sort_by { |meeting| [ meeting[:year], meeting[:week_number] ] }
  end

  def meeting_json(game)
    home_stat = game.college_game_stats.find { |stat| stat.college_id == game.home_college_id }
    away_stat = game.college_game_stats.find { |stat| stat.college_id == game.away_college_id }
    return nil unless home_stat&.final_score && away_stat&.final_score

    {
      year: game.week.season.year,
      week_number: game.week.number,
      home: { name: game.home_college.name, score: home_stat.final_score },
      away: { name: game.away_college.name, score: away_stat.final_score }
    }
  end

  # Wins in the series for each side across `meetings`.
  def series_json(game, meetings)
    return nil if meetings.empty?

    wins = Hash.new(0)
    meetings.each do |meeting|
      winner = meeting[:home][:score] > meeting[:away][:score] ? meeting[:home][:name] : meeting[:away][:name]
      wins[winner] += 1
    end
    { game.home_college.name => wins[game.home_college.name], game.away_college.name => wins[game.away_college.name] }
  end

  # Where the two teams sit in their conference's standings and who's near
  # the top, derived from the games themselves (the stored standings columns
  # lag until a whole gameweek has been committed).
  def conference_race_json(game)
    conference = conference_of(game.home_college_id)
    return division_race_json(game, conference) if divisions?(conference)

    table = conference_table(conference)
    positions = table.each_with_index.to_h { |row, index| [ row[:college_id], index + 1 ] }
    shown = table.first(STANDINGS_TABLE_SIZE).map { |row| row.except(:college_id) }

    {
      conference: conference,
      home_position: positions[game.home_college_id],
      away_position: positions[game.away_college_id],
      table: shown
    }
  end

  # Whether the conference splits into two or more named divisions this season, in which case the division
  # winners (not the top two teams overall) meet in the title game and the race is run division by division.
  def divisions?(conference)
    conference_divisions(conference).size >= 2
  end

  def conference_divisions(conference)
    @conference_divisions ||= {}
    @conference_divisions[conference] ||= conference_table(conference).filter_map { |row| row[:division] }.uniq
  end

  # The standings race for a divisional conference: where each team sits in its own division, with a table for
  # the division(s) of the two teams playing.
  def division_race_json(game, conference)
    table = conference_table(conference)
    home_division = division_of(game.home_college_id)
    away_division = division_of(game.away_college_id)
    position = lambda do |college_id, division|
      table.select { |row| row[:division] == division }.index { |row| row[:college_id] == college_id }&.+(1)
    end

    {
      conference: conference,
      divisional: true,
      home_division: home_division,
      away_division: away_division,
      same_division: home_division.present? && home_division == away_division,
      home_position: position.call(game.home_college_id, home_division),
      away_position: position.call(game.away_college_id, away_division),
      divisions: [ home_division, away_division ].compact.uniq.map do |division|
        { division: division, table: table.select { |row| row[:division] == division }.first(STANDINGS_TABLE_SIZE).map { |row| row.except(:college_id) } }
      end
    }
  end

  def division_of(college_id)
    college_seasons_by_college_id[college_id]&.division.presence
  end

  # Teams in a conference, best conference record first (ties broken the game's way within each division, as in the
  # review's standings), counting only games already played.
  def conference_table(conference)
    @conference_tables ||= {}
    @conference_tables[conference] ||= begin
      rows = college_seasons_by_college_id.values.select { |cs| cs.conference == conference }.map do |cs|
        results = results_for(cs.college_id)
        conf = record_json(results.select { |result| result[:conference_game] })
        overall = record_json(results)
        { college_id: cs.college_id, name: cs.college.name, division: cs.division.presence, user_coached: coached_college_ids.include?(cs.college_id),
          conference_record: conf, overall_record: overall, plays_this_week: week_games.any? { |g| [ g.home_college_id, g.away_college_id ].include?(cs.college_id) } }
      end
      by_id = rows.index_by { |row| row[:college_id] }
      divisions = rows.group_by { |row| row[:division] }
      groups = divisions.keys.compact.size >= 2 ? divisions.values : [ rows ]
      orders = groups.map { |group| tiebreaker.order(group.map { |row| row[:college_id] }) }
      orders.each { |ids| add_tie_notes(ids, by_id) }
      place = orders.flat_map { |ids| ids.each_with_index.to_a }.to_h
      rows.sort_by do |row|
        wins, losses = row[:conference_record].values_at(:wins, :losses)
        [ (wins + losses).zero? ? 0r : -Rational(wins, wins + losses), place[row[:college_id]] ]
      end
    end
  end

  # On a team level on conference record with the one listed below it: what puts it ahead. Only for the lead and our
  # coaches' teams, the ties the hosts would talk about.
  def add_tie_notes(ids, rows_by_id)
    ids.each_cons(2).with_index do |(ahead, behind), index|
      next unless index.zero? || [ ahead, behind ].any? { |id| coached_college_ids.include?(id) }

      note = tiebreaker.note(ahead, behind) unless tiebreaker.record(ahead).sum.zero?
      rows_by_id[ahead][:tiebreak] = note if note
    end
  end

  def tiebreaker
    @tiebreaker ||= ConferenceTiebreaker.for_season(@week.season, through_week_number: @week.number - 1)
  end

  # Other games this week that bear on this one: a conference game among the
  # teams at the top of one of our teams' standings, or a ranked game next to
  # one of our teams in the poll. Brief, so the hosts can name-check them.
  def elsewhere_json(game)
    ours = [ game.home_college_id, game.away_college_id ]
    others = week_games.reject { |other| other.id == game.id }
    entries = []

    others.each do |other|
      reason = ripple_reason(game, other, ours)
      next unless reason

      entries << { home: other.home_college.name, away: other.away_college.name, reason: reason }
    end

    entries.first(RIPPLE_GAME_LIMIT)
  end

  def ripple_reason(game, other, ours)
    if conference_game?(game) && conference_game?(other) && conference_of(other.home_college_id) == conference_of(game.home_college_id)
      conference = conference_of(game.home_college_id)
      table = conference_table(conference)
      top = divisions?(conference) ? table.group_by { |row| row[:division] }.values.flat_map { |rows| rows.first(2) } : table.first(4)
      top = top.map { |row| row[:college_id] }
      return (divisions?(conference) ? "division title race" : "conference title race") if ([ other.home_college_id, other.away_college_id ] & top).any?
    end

    our_ranks = ours.filter_map { |id| ranking_for(id) }
    other_ranks = [ other.home_college_id, other.away_college_id ].filter_map { |id| ranking_for(id) }
    if other_ranks.size == 2 && our_ranks.any? { |rank| other_ranks.any? { |r| (r - rank).abs <= POLL_NEIGHBOR_RANGE } }
      return "ranked teams right next to ours in the poll"
    end

    nil
  end

  # ---- film room ----------------------------------------------------------------

  def film_room_json(game)
    home = college_seasons_by_college_id[game.home_college_id]
    away = college_seasons_by_college_id[game.away_college_id]
    home_groups = home.position_group_averages
    away_groups = away.position_group_averages

    { matchups: position_matchups(home, away, home_groups, away_groups) + position_matchups(away, home, away_groups, home_groups) }
      .tap { |room| room[:matchups] = room[:matchups].compact.sort_by { |matchup| -matchup[:edge].abs } }
  end

  # How one team's offense lines up against the other's defense, three ways.
  def position_matchups(attack_cs, defend_cs, attack_groups, defend_groups)
    passing = average_of(attack_groups["Quarterbacks"], attack_groups["Wide Receivers"])
    [
      matchup_json("passing game vs. the secondary", attack_cs, defend_cs, passing, defend_groups["Secondary"]),
      matchup_json("offensive line vs. the defensive line", attack_cs, defend_cs, attack_groups["Offensive Line"], defend_groups["Defensive Line"]),
      matchup_json("running backs vs. the linebackers", attack_cs, defend_cs, attack_groups["Running Backs"], defend_groups["Linebackers"])
    ]
  end

  def matchup_json(label, attack_cs, defend_cs, attack_rating, defend_rating)
    return nil if attack_rating.nil? || defend_rating.nil?

    {
      label: label,
      offense: attack_cs.college.name,
      offense_rating: attack_rating,
      defense: defend_cs.college.name,
      defense_rating: defend_rating,
      edge: attack_rating - defend_rating
    }
  end

  def average_of(*values)
    present = values.compact
    present.empty? ? nil : (present.sum.to_f / present.size).round
  end

  # Who's worth watching besides the quarterback (he gets his own segment, see quarterback_json). Once a team's box
  # scores are all on file and it has played a couple of games, that's who has actually produced: the leading
  # rusher, the top two receivers, and the sack, tackle and interception leaders. Otherwise, and to fill any gap, the
  # best-rated players. Nobody who's out for this game: the injury list has him, and the next man moves up.
  KEY_OFFENSE_COUNT = 3
  KEY_DEFENSE_COUNT = 3
  MIN_GAMES_FOR_PRODUCTION_LEADERS = 2

  def key_players_json(college_season)
    leaders = production_leaders(college_season)
    out = out_ids(college_season)
    rated_offense = college_season.best_offensive_players(limit: 5 + out.size).reject { |player| player.position == "QB" || out.include?(player.id) }
    rated_defense = college_season.best_defensive_players(limit: KEY_DEFENSE_COUNT + out.size).reject { |player| out.include?(player.id) }
    {
      offense: (leaders[:offense] + rated_offense).uniq.first(KEY_OFFENSE_COUNT).map { |player| player_json(player) },
      defense: (leaders[:defense] + rated_defense).uniq.first(KEY_DEFENSE_COUNT).map { |player| player_json(player) }
    }
  end

  def production_leaders(college_season)
    college_id = college_season.college_id
    return { offense: [], defense: [] } unless full_stats?(college_id) && results_for(college_id).size >= MIN_GAMES_FOR_PRODUCTION_LEADERS

    totals = season_rows_by_student_season(college_season).transform_values { |rows| PlayerStatTotals.call(rows) }
    roster = college_season.student_seasons.includes(:student).index_by(&:id).except(*out_ids(college_season))
    top = lambda do |column, count, &filter|
      totals.select { |id, total| total[column].to_f.positive? && roster[id] && (filter.nil? || filter.call(roster[id])) }
            .sort_by { |_id, total| -total[column].to_f }.first(count).map { |id, _total| roster[id] }
    end

    not_qb = ->(player) { player.position != "QB" }
    {
      offense: top.call(:rushing_yards, 1, &not_qb) + top.call(:receiving_yards, 2, &not_qb),
      defense: top.call(:defense_sacks, 1) + top.call(:defense_tackles, 1) + top.call(:defense_interceptions, 1)
    }
  end

  def player_json(student_season)
    {
      name: student_season.student.name,
      position: student_season.position,
      overall: student_season.overall,
      dev_trait: student_season.dev_trait,
      class_year: student_season.class_year,
      season_stats: season_stats_for(student_season),
      last_game: player_last_game_json(student_season)
    }
  end

  # Season-to-date production through the week before this game, held back
  # for the first few weeks when it's too small a sample to talk about. Only
  # for a team whose every game so far has a box score on file: our coaches'
  # teams always (we upload them), and since the Dynasty API every team. Before
  # that, another team's player had just the one or two games he happened to
  # play against one of our teams, which would be misread as a season line.
  def season_stats_for(student_season)
    return nil if @week.number < SeasonWeeksSerializer::MIN_WEEK_NUMBER_FOR_SEASON_STATS
    return nil unless full_stats?(student_season.college_season.college_id)

    PlayerSeasonStats.call(student_season, through_week_number: @week.number - 1)
  end

  # His line in his team's latest game, judged (see PlayerGameForm), from Week 1 on: "fresh off a big game".
  def player_last_game_json(student_season)
    college_season = student_season.college_season
    latest = results_for(college_season.college_id).last
    return nil unless latest && full_stats?(college_season.college_id)

    rows = season_rows_by_student_season(college_season)[student_season.id] || []
    form = PlayerGameForm.call(rows, game_id: latest[:game_id])
    form&.merge(week_number: latest[:week_number], opponent: latest[:opponent])
  end

  # Whether every game this team has played so far has player stats on file (coached teams always count, as before).
  def full_stats?(college_id)
    return true if coached_college_ids.include?(college_id)

    @full_stats ||= {}
    return @full_stats[college_id] if @full_stats.key?(college_id)

    played = results_for(college_id).map { |result| result[:game_id] }
    college_season = college_seasons_by_college_id[college_id]
    with_stats = college_season ? season_rows_by_student_season(college_season).values.flatten.map(&:game_id).uniq : []
    @full_stats[college_id] = played.any? && (played - with_stats).empty?
  end

  # student_season_id => its StudentGameStat rows this season before this week, one query per team.
  def season_rows_by_student_season(college_season)
    @season_rows ||= {}
    @season_rows[college_season.id] ||= StudentGameStat.joins(:student_season, game: :week)
                                                       .where(student_seasons: { college_season_id: college_season.id })
                                                       .where(weeks: { season_id: @season.id })
                                                       .where("weeks.number < ?", @week.number)
                                                       .to_a.group_by(&:student_season_id)
  end

  # ---- last game & national ranks ---------------------------------------------------

  # The team's most recent game in a bit more than the score: yards both ways, turnovers, and its best individual
  # performances (its own players only), so the hosts can say what kind of day it was.
  LAST_GAME_STANDOUTS = 2

  def last_game_json(college_season, latest)
    return nil unless latest

    game = all_games.find { |candidate| candidate.id == latest[:game_id] }
    own = game.college_game_stats.find { |stat| stat.college_id == college_season.college_id }
    opponent = game.college_game_stats.find { |stat| stat.college_id != college_season.college_id }
    opponent = nil unless opponent&.box_score?
    {
      result: latest.except(:game_id, :conference_game),
      total_yards: own.box_score? ? own.total_offense : nil,
      yards_allowed: opponent&.total_offense,
      turnovers: own.box_score? ? own.turnovers : nil,
      takeaways: opponent&.turnovers,
      standouts: standouts_json(college_season, game)
    }.compact
  end

  def standouts_json(college_season, game)
    return [] unless full_stats?(college_season.college_id)

    rows = season_rows_by_student_season(college_season).values.flatten.select { |row| row.game_id == game.id }
    roster = college_season.student_seasons.includes(:student).index_by(&:id)
    rows.sort_by { |row| -row.performance_score }.first(LAST_GAME_STANDOUTS).filter_map do |row|
      player = roster[row.student_season_id]
      line = PlayerSeasonStats.from_rows([ row ])
      next unless player && line && row.performance_score.positive?

      { name: player.student.name, position: player.position, stats: line.except(:games_played) }
    end
  end

  # Where a team ranks nationally (every FBS team, from the league sync's Team Stats) in the stats a broadcast quotes,
  # through the last week before this one. nil without a snapshot (FCS teams, seasons before the Dynasty API).
  NATIONAL_RANK_STATS = {
    scoring_offense: [ ->(s) { s.per_game(:points_scored) }, :desc ],
    total_offense: [ ->(s) { s.per_game(:total_offensive_yards) }, :desc ],
    passing_offense: [ ->(s) { s.per_game(:passing_yards) }, :desc ],
    rushing_offense: [ ->(s) { s.per_game(:rushing_yards) }, :desc ],
    scoring_defense: [ ->(s) { s.per_game(:points_allowed) }, :asc ],
    total_defense: [ ->(s) { s.per_game(:total_yards_allowed) }, :asc ],
    passing_defense: [ ->(s) { s.per_game(:passing_yards_allowed) }, :asc ],
    rushing_defense: [ ->(s) { s.per_game(:rushing_yards_allowed) }, :asc ],
    sacks: [ ->(s) { s.per_game(:defensive_sacks) }, :desc ],
    turnover_margin: [ ->(s) { s.turnover_margin }, :desc ]
  }.freeze

  def national_ranks_json(college_season)
    snapshot = national_snapshots[college_season.id]
    return nil unless snapshot

    ranks = NATIONAL_RANK_STATS.to_h do |stat, (value_of, _direction)|
      value = value_of.call(snapshot)
      [ stat, value.nil? ? nil : { rank: national_rank(stat, value), value: value.is_a?(Float) ? value.round(1) : value } ]
    end
    { through_week_number: snapshot.week.number, games: snapshot.games_played, teams: national_snapshots.size, ranks: ranks.compact }
  end

  # 1 + the number of teams strictly better, so ties share a rank.
  def national_rank(stat, value)
    value_of, direction = NATIONAL_RANK_STATS.fetch(stat)
    @national_values ||= {}
    values = @national_values[stat] ||= national_snapshots.values.filter_map { |snapshot| value_of.call(snapshot) }
    1 + values.count { |other| direction == :desc ? other > value : other < value }
  end

  def national_snapshots
    @national_snapshots ||= TeamStatSnapshot.entering_week(
      @season, @week.number,
      games_played: college_seasons_by_college_id.to_h { |college_id, college_season| [ college_season.id, results_for(college_id).size ] }
    )
  end

  # Players from this team on the Heisman watch list for this game, with the
  # usual player detail (production included), whoever's side they're on.
  def heisman_candidates_for(college_id)
    @heisman_candidates ||= heisman_week ? heisman_week.heisman_candidates.includes(student_season: [ :student, { college_season: :college } ]).to_a : []
    @heisman_candidates.select { |candidate| candidate.student_season.college_season.college_id == college_id }
                       .map { |candidate| player_json(candidate.student_season) }
  end

  # The watch list entering this week, or the latest earlier one on file.
  def heisman_week
    return @heisman_week if defined?(@heisman_week)

    @heisman_week = @season.weeks.where("number <= ?", @week.number).order(number: :desc)
                           .find { |week| week.heisman_candidates.exists? }
  end

  # The quarterback who actually plays: the one with the most pass attempts so
  # far this season, since a coach doesn't always start his highest-rated QB
  # (some prefer a faster, lower-rated one). A QB who's out for this game is
  # skipped. Before anyone has thrown a pass (Week 1), it's the highest-rated
  # healthy QB. When the starter isn't the top-rated QB on the roster, the
  # higher-rated one is noted so the hosts can use it.
  def quarterback_json(college_id)
    quarterbacks = college_seasons_by_college_id[college_id].student_seasons
                                                            .includes(:student, injuries: { game: :week })
                                                            .where(position: "QB").to_a
    return nil if quarterbacks.empty?

    attempts = passing_attempts_by_student_season(quarterbacks.map(&:id))
    available = quarterbacks.reject { |qb| out_for_this_game?(qb) }.presence || quarterbacks
    starter = available.max_by { |qb| [ attempts[qb.id].to_i, qb.overall || -1 ] }
    top_rated = quarterbacks.max_by { |qb| qb.overall || -1 }

    player_json(starter).merge(
      over_higher_rated: top_rated != starter && top_rated.overall.to_i > starter.overall.to_i ? { name: top_rated.student.name, overall: top_rated.overall } : nil
    )
  end

  def passing_attempts_by_student_season(student_season_ids)
    StudentGameStat.joins(game: :week)
                   .where(student_season_id: student_season_ids)
                   .where("weeks.number < ?", @week.number)
                   .group(:student_season_id).sum(:passing_attempts)
  end

  def out_for_this_game?(student_season)
    previous_week = @season.weeks.find_by(number: @week.number - 1)
    return false unless previous_week

    student_season.injuries.any? { |injury| injury.active_as_of?(previous_week) && injury_status(injury) != "returning_this_game" }
  end

  # Ids of the team's players who are out for this game.
  def out_ids(college_season)
    (@out_ids ||= {})[college_season.id] ||= college_season.student_seasons.where(id: Injury.select(:student_season_id))
                                                           .includes(injuries: { game: :week })
                                                           .select { |player| out_for_this_game?(player) }.map(&:id)
  end

  # Players hurt as of the previous week's games: the injury that matters for
  # this game is either "out for it" or "back for it".
  def injuries_json(college_season)
    previous_week = @season.weeks.find_by(number: @week.number - 1)
    return [] unless previous_week

    roster = college_season.student_seasons.includes(:student, injuries: { game: :week }).to_a
    roster.flat_map(&:injuries).select { |injury| injury.active_as_of?(previous_week) }.map do |injury|
      injury_json(injury, roster)
    end
  end

  def injury_json(injury, roster)
    student_season = injury.student_season
    depth = roster.select { |player| player.position == student_season.position && player.overall.present? }
                  .sort_by { |player| -player.overall }
    replacement = depth.find { |player| player.id != student_season.id }

    {
      name: student_season.student.name,
      position: student_season.position,
      overall: student_season.overall,
      starter: depth.first&.id == student_season.id,
      description: injury.description,
      status: injury_status(injury),
      season_stats: season_stats_for(student_season),
      replacement: replacement && { name: replacement.student.name, overall: replacement.overall }
    }
  end

  # out_for_season, out_this_game, or returning_this_game.
  def injury_status(injury)
    return "out_for_season" if injury.out_for_season?

    injury.return_week_number > @week.number ? "out_this_game" : "returning_this_game"
  end

  # ---- also on the board --------------------------------------------------------

  ALSO_ON_LIMIT = 8

  # A heads-up list of games we have no stake in: games between two teams from
  # a conference one of our coaches is in (the rest of the league), and ranked
  # vs. ranked games anywhere. Ranked matchups come first, best-ranked first,
  # then the rest by kickoff. No bets are made on these, so nothing is locked
  # for them; they just carry a line when both teams can be rated.
  def also_on_json
    return [] if postseason?

    our_ids = our_week_games.map(&:id)
    entries = week_games.reject { |game| our_ids.include?(game.id) }.filter_map { |game| also_on_entry(game) }

    entries.sort_by { |entry| [ entry[:ranked_matchup] ? 0 : 1, entry[:best_rank] || 99, entry[:time].to_s ] }
           .first(ALSO_ON_LIMIT).map { |entry| entry.except(:best_rank) }
  end

  def also_on_entry(game)
    home_rank = ranking_for(game.home_college_id)
    away_rank = ranking_for(game.away_college_id)
    ranked_matchup = home_rank.present? && away_rank.present?
    league_game = both_in_coached_conference?(game)
    return nil unless ranked_matchup || league_game

    {
      conference: league_game ? conference_of(game.home_college_id) : nil,
      ranked_matchup: ranked_matchup,
      best_rank: [ home_rank, away_rank ].compact.min,
      time: game.time&.iso8601,
      broadcast: broadcast_text(game),
      away: also_on_team(game.away_college_id),
      home: also_on_team(game.home_college_id),
      neutral_site: game.neutral_site?,
      line: also_on_line(game)
    }
  end

  def both_in_coached_conference?(game)
    coached_conferences = coached_college_seasons.filter_map(&:conference).to_set
    [ game.home_college_id, game.away_college_id ].all? { |id| coached_conferences.include?(conference_of(id)) }
  end

  def also_on_team(college_id)
    college_season = college_seasons_by_college_id[college_id]
    { name: college_season.college.name, ranking: ranking_for(college_id),
      record: record_json(results_for(college_id)), standout: also_on_standout(college_season) }
  end

  # The one name to drop for a team we're not previewing: whoever has produced the most this season (the sum of his
  # games' StudentGameStat#performance_score), with his season line and how his last game went. nil without full box
  # scores on file (see full_stats?).
  def also_on_standout(college_season)
    return nil unless full_stats?(college_season.college_id)

    id, _score = season_rows_by_student_season(college_season)
                 .transform_values { |rows| rows.sum(&:performance_score) }
                 .select { |_id, score| score.positive? }.max_by { |_id, score| score }
    return nil unless id

    player = college_season.student_seasons.includes(:student).find(id)
    rows = season_rows_by_student_season(college_season)[id]
    last = player_last_game_json(player)
    { name: player.student.name, position: player.position,
      season_stats: PlayerSeasonStats.from_rows(rows), last_game_verdict: last&.dig(:verdict) }
  end

  # The house line for a game we're not betting, or nil when a team can't be
  # rated (so a placeholder number never gets read as a real line).
  def also_on_line(game)
    lines = @line_maker.call(game, @week.number)
    return nil unless lines[:rated]

    favorite_home = lines[:favorite] == "home"
    { favorite: (favorite_home ? game.home_college : game.away_college).name, spread: lines[:spread].abs, total: lines[:total] }
  end

  # ---- pick ledger -------------------------------------------------------------

  # The hosts' record entering this week plus how their most recent bets went,
  # so the show can open on where the scoreboard stands. "Most recent" is the
  # latest earlier week that has bets, not just the week before: a week with no
  # games for our teams (all byes) has no Big Game Breakdown, so the bets from
  # the week before it still get their recap.
  def pick_ledger_json
    recap_week = last_picked_week_number
    {
      season_record: @scorecard.record(through_week_number: @week.number - 1),
      last_week_number: recap_week,
      last_week: recap_week ? @scorecard.week_results(recap_week) : []
    }
  end

  def last_picked_week_number
    GamePick.joins(game: :week)
            .where(weeks: { season_id: @season.id })
            .where("weeks.number < ?", @week.number)
            .maximum("weeks.number")
  end
end
