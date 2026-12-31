# Who can still reach each conference's title game: the finalists under every combination of results in the conference
# games left, by the game's own tiebreakers (ConferenceTiebreaker). Top 25 Outlook narrows the combinations down to the ones
# that fit the results it knows, so a team is in for sure, still alive or out without repeating any of this in JavaScript.
#
# The last tiebreaker is the poll, which is itself a projection until it comes out. A place that comes down to it goes to the
# better projected team, but every team in that tie is also listed as `possible`, so none of them counts as in or out for sure.
#
# Combinations double with every game, so a conference with more than MAX_OPEN_GAMES left is skipped: in practice there's
# nothing until the last week or so of conference play.
class ConferenceTitleRaces
  MAX_OPEN_GAMES = 10

  # games: Dynasty API schedule games before the title games. points: (name, :win / :loss / nil for the expected result) =>
  # ranking points after the week. favored: (home, away) => whether the home team is expected to win.
  def initialize(season, games:, college_ids:, points:, favored:)
    @season = season
    @games = games
    @college_ids = college_ids
    @names = college_ids.invert
    @points = points
    @favored = favored
  end

  # [{ conference:, teams: [name], games: [{ key:, home_favored: }], outcomes: [{ finalists: [name], possible: [name] }], by_result: [index] }]
  # by_result has an index into outcomes for every combination: bit n of its position is set when the home team won game n.
  def call
    teams = @season.college_seasons.where.not(conference: [ nil, "", *ConferenceTitleMatchups::NONE ]).where(college_id: @names.keys)
    teams.group_by(&:conference).sort.filter_map { |conference, members| race(conference, members) }
  end

  private

  def race(conference, members)
    names = members.map { |member| @names[member.college_id] }
    played, open = @games.select { |game| names.include?(game.dig("home", "team")) && names.include?(game.dig("away", "team")) }
                         .partition { |game| game["played"] }
    return if played.empty? || open.size > MAX_OPEN_GAMES

    results = played.map { |game| result(game, game.dig("home", "score") > game.dig("away", "score")) }
    divisions = members.group_by { |member| member.division.presence }.except(nil).values.map { |group| group.map { |member| @names[member.college_id] } }
    pools = divisions.size == 2 ? divisions.map { |division| [ division, 1 ] } : [ [ names, 2 ] ]

    combinations = (0...(2**open.size)).map do |bits|
      outcome(pools, names, results, open.each_with_index.map { |game, index| result(game, bits[index] == 1) })
    end
    outcomes = combinations.uniq
    index = outcomes.each_with_index.to_h
    { conference: conference, teams: names, outcomes: outcomes, by_result: combinations.map { |combination| index[combination] },
      games: open.map { |game| { key: game["key"], home_favored: @favored.call(game.dig("home", "team"), game.dig("away", "team")) } } }
  end

  # [winner, loser]
  def result(game, home_won)
    teams = [ game.dig("home", "team"), game.dig("away", "team") ]
    home_won ? teams : teams.reverse
  end

  def outcome(pools, names, results, assumed)
    outcomes = assumed.flat_map { |winner, loser| [ [ winner, :win ], [ loser, :loss ] ] }.to_h
    rankings = names.sort_by { |name| -@points.call(name, outcomes[name]) }.each_with_index.to_h { |name, index| [ name, index + 1 ] }
    tiebreaker = ConferenceTiebreaker.new(results: results + assumed, rankings: rankings, names: names.index_with(&:itself))

    finalists, possible = [], []
    pools.each do |pool, places|
      order = tiebreaker.order(pool)
      finalists.concat(order.first(places))
      reason = tiebreaker.reason(order[places - 1], order[places])
      possible.concat(reason.among) if reason && %i[ranking unresolved].include?(reason.step)
    end
    { finalists: finalists, possible: possible }
  end
end
