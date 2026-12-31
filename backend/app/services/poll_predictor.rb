# What each team's ranking points would be after this week with a win, a loss or a bye, which is enough to work out how
# high a team can climb this week (the Top 25 ceiling page does that).
#
# How the game ranks teams, worked out in December 2026 from Dynasty API's weekly standings (which rank all 138 FBS
# teams, not just 25) for ten weeks of 2029: a running points total. Each week a team keeps a share of its points and the
# result moves it, so what matters is where it already was, whether it just won or lost, how many wins since its last loss
# and, a little, how highly the opponent is ranked (mostly how far below it was, after a loss). Nothing is ever re-judged from the full résumé. Margin of victory, home
# field, prestige, team overall, record, wins over ranked teams and being user-coached added nothing on held-out weeks.
#
# Checked on weeks the numbers weren't fitted to: 71% of Top 25 teams within one spot, 92% within three, and any two teams
# in the top 40 in the right order 95% of the time. The same numbers put pairs of ranked teams in the right order 91-96% of
# the time in 2026-2028, before and after the CFP poll takes over in Week 10, so one formula covers both polls.
#
# The bad-loss part (LOSS[:gap]) was added after top teams fell further than predicted when they lost to weak ones. It cut
# the average Top 25 miss on held-out weeks from 1.37 spots to 1.24 and put more 2026-2028 pairs in order, but was no
# better when trained only on earlier weeks. A No. 1 losing to a weak team is still likely to be projected too high.
#
# Two weeks work differently (2026-2028 polls, 30 title games). The poll doesn't move after Week 14, which is only
# Army-Navy, so that week the page looks ahead to the conference title games. And losing a title game costs about a tenth of
# what a loss usually does: with that, ranked teams land one spot off on average instead of 2.3, and leaving any one season
# out gives the same tenth. Nothing is projected once the bowls start: how the poll moves then hasn't been worked out.
#
# Dynasty API also has a score for most of the current week's games it still marks as not played (`reported` on a game).
# They are the game's real results: on 2026-12-31 (2029 Week 13) all 46 such games that were final on the in-game ticker
# of a user's stream had exactly that score, and the 8 live ones fit. The 7 kicking off Saturday at 8 PM or later hadn't
# started on the ticker, so theirs are passed on as unconfirmed. Only Top 25 Outlook uses these; they are never saved.
#
# The points themselves aren't in the API: they're replayed from the season's first full ranking, and every week the
# values are handed back out in the order the game really had, so an error never carries over.
class PollPredictor
  # Points by rank at the start of the replay: 1 - SPREAD * (rank - 1) / 137 - TOP * ln(rank) / ln(138).
  START_SPREAD = 0.8717
  START_TOP = 2.4603
  # Share of its points a team keeps, what the result adds, and the share of the opponent's points added on top.
  # gap: a loss also costs this share of how far the opponent was below the team, so losing to a weak team hurts more.
  WIN = { keep: 0.8928, add: -0.0252, opponent: 0.0359 }.freeze
  LOSS = { keep: 0.7295, add: -0.5193, opponent: 0.0071, gap: 0.1069 }.freeze
  BYE = { keep: 0.9131, add: -0.0619 }.freeze
  # How far a title game loss goes from a bye toward a normal loss.
  TITLE_LOSS_SHARE = 0.1

  # Dynasty API's week numbers (one more than the game's): Week 14, only Army-Navy, and conference championship week.
  ARMY_NAVY_WEEK = 15
  TITLE_WEEK = 16

  # Saturday kickoffs from this hour (PM) on have a reported score nobody has checked against the game.
  UNCONFIRMED_FROM = 8

  # An FCS opponent's points (below every FBS team).
  FCS_POINTS = -2.5774

  def initialize(season, client: DynastyApi::Client.new)
    @season = season
    @client = client
    @datasets = DynastyApi::Datasets.new(client, season)
  end

  # nil when there's nothing to project (no rankings for this season, or no games in the current week).
  def call
    return if rankings.empty? || current_week > TITLE_WEEK || games.empty?

    { week: { label: title_week? ? "conference championships" : @datasets.week_labels[current_week],
              next_label: title_week? ? nil : @datasets.week_labels[current_week + 1],
              championships: title_week?, looking_ahead: current_week == ARMY_NAVY_WEEK },
      last_week: last_week_check,
      teams: teams_json,
      title_races: title_races,
      games: games.map { |game| game_json(game) } }
  end

  private

  # Dynasty API's week number (1 is the game's "Week 0") => { team name => rank }, every week it has.
  def rankings
    @rankings ||= standings_by_week.transform_values do |teams|
      teams.select { |team| team["rank"].to_i.positive? }.to_h { |team| [ team["name"], team["rank"] ] }
    end.reject { |_week, ranks| ranks.empty? }.sort.to_h
  end

  def standings_by_week
    @standings_by_week ||= @client.periods.select { |period| period["season"] == @season.year }.filter_map do |period|
      number = period["season_text"].to_s[/Wk (\d+)/, 1] or next
      [ number.to_i, @client.standings(period: period["id"])["data"] ]
    end.to_h
  end

  def current_week = rankings.keys.last

  # Whether the games to project are the title games: in their own week, and in the week before.
  def title_week? = current_week >= ARMY_NAVY_WEEK

  # The games to project.
  def games
    @games ||= title_week? ? title_games : games_in(current_week)
  end

  # The schedule's title games once it lists them, else worked out from the standings. Both get the same keys, so results
  # set on the page in Week 14 still count the week after.
  def title_games
    listed = games_in(TITLE_WEEK).presence || expected_title_games
    listed.map { |game| game.merge("key" => "title-#{game.values_at('home', 'away').map { |side| side['team'] }.sort.join('-')}") }
  end

  def expected_title_games
    names = rankings[current_week].keys.index_by { |name| colleges.find(name)&.id }
    ConferenceTitleMatchups.new(@season).call.filter_map do |matchup|
      home, away = names.values_at(*matchup[:college_ids])
      { "home" => { "team" => home }, "away" => { "team" => away }, "played" => false } if home && away
    end
  end

  # Bowls are left out until their matchups are real (see DynastyApi::Datasets#bowls_set?).
  def games_in(week)
    @games_by_week ||= (@datasets.bowls_set? ? @datasets.api_schedule : @datasets.api_schedule - @datasets.bowl_games).group_by { |game| game["week"] }
    @games_by_week[week] || []
  end

  # Points going into a week: replayed from the first ranking, put back in the real order wherever there is one.
  def points_entering(week)
    @points ||= {}
    @points[week] ||=
      if week == rankings.keys.first
        rankings[week].transform_values { |rank| 1 - (START_SPREAD * (rank - 1) / 137.0) - (START_TOP * Math.log(rank) / Math.log(138)) }
      else
        in_real_order(projected_points(week - 1), rankings[week])
      end
  end

  def in_real_order(points, ranks)
    return points if ranks.nil?

    ranks.keys.sort_by { |name| ranks[name] }.zip(points.values.sort.reverse).to_h.transform_values { |value| value || points.values.min }
  end

  # Points after a week's played games; a team without one had a bye.
  def projected_points(week)
    before = points_entering(week)
    return before if week == ARMY_NAVY_WEEK

    results = games_in(week).select { |game| game["played"] }.each_with_object({}) do |game, memo|
      home, away = game.values_at("home", "away")
      memo[home["team"]] = [ home["score"] > away["score"] ? :win : :loss, away["team"] ]
      memo[away["team"]] = [ away["score"] > home["score"] ? :win : :loss, home["team"] ]
    end
    before.to_h { |name, _points| [ name, after(before, name, *results.fetch(name, [ :bye, nil ]), title_week: week == TITLE_WEEK) ] }
  end

  # result: :win, :loss or :bye.
  def after(points, name, result, opponent, title_week: title_week?)
    change = { win: WIN, loss: LOSS, bye: BYE }.fetch(result)
    value = (change[:keep] * points[name]) + change[:add]
    value += change[:opponent] * points.fetch(opponent, FCS_POINTS) if change[:opponent]
    value -= change[:gap] * [ points[name] - points.fetch(opponent, FCS_POINTS), 0 ].max if change[:gap]
    return value unless title_week && result == :loss

    bye = after(points, name, :bye, nil)
    bye + (TITLE_LOSS_SHARE * (value - bye))
  end

  # Each conference's race for its title game (ConferenceTitleRaces). Once the title games are the ones projected, their teams
  # are simply in and the rest are out.
  def title_races
    if title_week?
      conferences = @season.college_seasons.pluck(:college_id, :conference).to_h
      return games.filter_map do |game|
        finalists = game.values_at("home", "away").map { |side| side["team"] }
        conference = conferences[colleges.find(finalists.first)&.id].presence or next
        members = rankings[current_week].keys.select { |name| conferences[colleges.find(name)&.id] == conference }
        { conference: conference, teams: members, games: [], outcomes: [ { finalists: finalists, possible: [] } ], by_result: [ 0 ] }
      end
    end

    points = points_entering(current_week)
    ConferenceTitleRaces.new(
      @season,
      games: @datasets.api_schedule.select { |game| game["week"] < TITLE_WEEK },
      college_ids: points.keys.index_with { |name| colleges.find(name)&.id }.compact,
      points: ->(name, result) { points_after_week(points, name, result) },
      favored: method(:home_favored?)
    ).call
  end

  # A team's points after this week, with its result if given, else the reported or expected one.
  def points_after_week(points, name, result)
    @games_by_team ||= games.flat_map { |game| %w[home away].map { |side| [ game.dig(side, "team"), game ] } }.to_h
    game = @games_by_team[name] or return after(points, name, :bye, nil)

    home, away = game.values_at("home", "away")
    opponent = home["team"] == name ? away["team"] : home["team"]
    result ||= begin
      score = game["played"] ? { home_score: home["score"], away_score: away["score"] } : reported_score(game)
      home_won = score ? score[:home_score] > score[:away_score] : home_favored?(home["team"], away["team"])
      home_won == (home["team"] == name) ? :win : :loss
    end
    after(points, name, result, opponent)
  end

  # How the formula did on the latest rankings: Top 25 teams it had within one spot, given the week before.
  def last_week_check
    # Nothing to check after Week 14: the poll didn't move.
    return if current_week - 1 == ARMY_NAVY_WEEK || !rankings.key?(current_week - 1)

    projected = projected_points(current_week - 1).sort_by { |_name, points| -points }.map(&:first)
    top = rankings[current_week].select { |_name, rank| rank <= 25 }
    { within_one: top.count { |name, rank| ((projected.index(name) || 999) + 1 - rank).abs <= 1 }, total: top.size }
  end

  def teams_json
    points = points_entering(current_week)
    opponents = games.each_with_object({}) do |game, memo|
      home, away = game.values_at("home", "away").map { |side| side["team"] }
      memo[home] = away
      memo[away] = home
    end
    coached = @season.college_seasons.where.not(coach_id: nil).pluck(:college_id).to_set
    records = records_entering(title_week? ? TITLE_WEEK : current_week)
    ranked = rankings[current_week].keys.filter_map { |name| colleges.find(name) }
    ActiveRecord::Associations::Preloader.new(records: ranked, associations: { logo_attachment: :blob }).call

    rankings[current_week].sort_by(&:last).map do |name, rank|
      opponent = opponents[name]
      college = colleges.find(name)
      { name: name, abbrev: college&.abbrev, logo_url: (college.logo.url if college&.logo&.attached?), rank: rank,
        coached: coached.include?(college&.id),
        wins: records[name][0], losses: records[name][1],
        if_win: opponent && after(points, name, :win, opponent), if_loss: opponent && after(points, name, :loss, opponent),
        if_bye: after(points, name, :bye, nil) }
    end
  end

  # Records before this week's games: the standings' own already count the ones played early.
  def records_entering(week)
    records = Hash.new { |hash, name| hash[name] = [ 0, 0 ] }
    @datasets.api_schedule.select { |game| game["played"] && game["week"] < week }.each do |game|
      home, away = game.values_at("home", "away")
      records[home["team"]][home["score"] > away["score"] ? 0 : 1] += 1
      records[away["team"]][away["score"] > home["score"] ? 0 : 1] += 1
    end
    records
  end

  def game_json(game)
    home, away = game.values_at("home", "away")
    { key: game["key"], home: home["team"], away: away["team"], played: game["played"],
      home_score: (home["score"] if game["played"]), away_score: (away["score"] if game["played"]),
      home_won: game["played"] ? home["score"] > away["score"] : nil, home_favored: home_favored?(home["team"], away["team"]),
      reported: reported_score(game) }
  end

  # The score the API has for a game it doesn't count as played, or nil. A user's game is 0-0 until it's played. Only the
  # current week's, read since the week began: any other week's could be left over.
  def reported_score(game)
    return if game["played"] || game["week"] != current_week || !read_this_week?(game)

    home, away = game.values_at("home", "away").map { |side| side["score"].to_i }
    { home_score: home, away_score: away, confirmed: !late_kickoff?(game) } if home != away
  end

  def read_this_week?(game)
    period = @client.league["current_period"] || {}
    return false unless period["season_text"].to_s[/Wk (\d+)/, 1].to_i == current_week && period["first_seen_at"] && game["updated_at"]

    Time.zone.parse(game["updated_at"]) >= Time.zone.parse(period["first_seen_at"])
  end

  # `result` is the kickoff ("8:30 PM") until the game is played.
  def late_kickoff?(game)
    hour = game["result"].to_s[/\A(\d+):\d+ PM\z/, 1].to_i
    game["date"].to_s.start_with?("Sat") && hour.between?(UNCONFIRMED_FROM, 11)
  end

  # The expected winner of a game not played yet: the higher team overall, the home team if they're level.
  def home_favored?(home, away)
    @overalls ||= standings_by_week[current_week].to_h { |team| [ team["name"], team["overall"].to_i ] }
    @overalls.fetch(home, 0) >= @overalls.fetch(away, 0)
  end

  def colleges
    @colleges ||= DynastyRewired::CollegeLookup.new
  end
end
