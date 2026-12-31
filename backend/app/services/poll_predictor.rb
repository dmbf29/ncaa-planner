# What each team's ranking points would be after this week with a win, a loss or a bye, which is enough to work out how
# high a team can climb this week (the Top 25 ceiling page does that).
#
# How the game ranks teams, worked out in December 2026 from Dynasty API's weekly standings (which rank all 138 FBS
# teams, not just 25) for ten weeks of 2029: a running points total. Each week a team keeps a share of its points and the
# result moves it, so what matters is where it already was, whether it just won or lost, how many wins since its last loss
# and, a little, how highly the opponent is ranked. Nothing is ever re-judged from the full résumé. Margin of victory, home
# field, prestige, team overall, record, wins over ranked teams and being user-coached added nothing on held-out weeks.
#
# Checked on weeks the numbers weren't fitted to: 69% of Top 25 teams within one spot, 91% within three, and any two teams
# in the top 40 in the right order 95% of the time. The same numbers put pairs of ranked teams in the right order 91-96% of
# the time in 2026-2028, before and after the CFP poll takes over in Week 10, so one formula covers both polls.
#
# The points themselves aren't in the API: they're replayed from the season's first full ranking, and every week the
# values are handed back out in the order the game really had, so an error never carries over.
class PollPredictor
  # Points by rank at the start of the replay: 1 - SPREAD * (rank - 1) / 137 - TOP * ln(rank) / ln(138).
  START_SPREAD = 1.0214
  START_TOP = 2.379
  # Share of its points a team keeps, what the result adds, and the share of the opponent's points added on top.
  WIN = { keep: 0.8889, add: -0.0266, opponent: 0.0349 }.freeze
  LOSS = { keep: 0.7020, add: -0.5300, opponent: 0.0327 }.freeze
  BYE = { keep: 0.9087, add: -0.0799 }.freeze
  # An FCS opponent's points (below every FBS team).
  FCS_POINTS = -2.366

  def initialize(season, client: DynastyApi::Client.new)
    @season = season
    @client = client
    @datasets = DynastyApi::Datasets.new(client, season)
  end

  # nil when there's nothing to project (no rankings for this season, or no games in the current week).
  def call
    return if rankings.empty? || games_in(current_week).empty?

    { week: { label: @datasets.week_labels[current_week], next_label: @datasets.week_labels[current_week + 1] },
      last_week: last_week_check,
      teams: teams_json,
      games: games_in(current_week).map { |game| game_json(game) } }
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
    results = games_in(week).select { |game| game["played"] }.each_with_object({}) do |game, memo|
      home, away = game.values_at("home", "away")
      memo[home["team"]] = [ home["score"] > away["score"] ? WIN : LOSS, away["team"] ]
      memo[away["team"]] = [ away["score"] > home["score"] ? WIN : LOSS, home["team"] ]
    end
    before.to_h { |name, _points| [ name, after(before, name, *results.fetch(name, [ BYE, nil ])) ] }
  end

  def after(points, name, result, opponent)
    value = (result[:keep] * points[name]) + result[:add]
    result[:opponent] ? value + (result[:opponent] * points.fetch(opponent, FCS_POINTS)) : value
  end

  # How the formula did on the latest rankings: Top 25 teams it had within one spot, given the week before.
  def last_week_check
    return unless rankings.key?(current_week - 1)

    projected = projected_points(current_week - 1).sort_by { |_name, points| -points }.map(&:first)
    top = rankings[current_week].select { |_name, rank| rank <= 25 }
    { within_one: top.count { |name, rank| ((projected.index(name) || 999) + 1 - rank).abs <= 1 }, total: top.size }
  end

  def teams_json
    points = points_entering(current_week)
    opponents = games_in(current_week).each_with_object({}) do |game, memo|
      home, away = game.values_at("home", "away").map { |side| side["team"] }
      memo[home] = away
      memo[away] = home
    end
    coached = @season.college_seasons.where.not(coach_id: nil).pluck(:college_id).to_set
    records = records_entering(current_week)

    rankings[current_week].sort_by(&:last).map do |name, rank|
      opponent = opponents[name]
      { name: name, abbrev: colleges.find(name)&.abbrev, rank: rank, coached: coached.include?(colleges.find(name)&.id),
        wins: records[name][0], losses: records[name][1],
        if_win: opponent && after(points, name, WIN, opponent), if_loss: opponent && after(points, name, LOSS, opponent),
        if_bye: after(points, name, BYE, nil) }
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
      home_won: game["played"] ? home["score"] > away["score"] : nil, home_favored: home_favored?(home["team"], away["team"]) }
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
