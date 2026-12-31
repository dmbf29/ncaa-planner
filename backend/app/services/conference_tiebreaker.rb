# Orders teams the way the game does: conference win percentage, then EA's published tiebreakers (College Football 26
# dynasty deep dive, "Tie Goes to the Runner"): head-to-head, then record against common conference opponents, then CFP
# ranking. Head-to-head only counts when all the tied teams have played each other. Overall record and point
# differential are NOT tiebreakers. EA doesn't say what happens once some of the tied teams are separated; starting again
# with those still level fits every tie that decided a title game place in our 2026-2028 seasons.
#
# Teams level through all of it are listed by name and `reason` is :unresolved, so nobody is said to hold an edge.
class ConferenceTiebreaker
  RULE = "head-to-head (only if all the tied teams have played each other), then record against common conference " \
         "opponents, then the national (CFP) ranking".freeze

  Reason = Struct.new(:step, :ahead, :behind, :tied, :among) # tied: all level on record; among: those left at this step

  # The season's own order: conference games through a week, with the poll that came out of that week (or the latest
  # one before it).
  def self.for_season(season, through_week_number: nil)
    conferences = season.college_seasons.pluck(:college_id, :conference).to_h
    games = Game.joins(:week).where(weeks: { season_id: season.id, post_season: false, conference_championship: false })
    games = games.where(weeks: { number: ..through_week_number }) if through_week_number
    results = games.includes(:college_game_stats).filter_map do |game|
      next if conferences[game.home_college_id].blank? || conferences[game.home_college_id] != conferences[game.away_college_id]

      scores = game.college_game_stats.to_h { |stat| [ stat.college_id, stat.final_score ] }
      home, away = scores.values_at(game.home_college_id, game.away_college_id)
      next unless home && away

      home > away ? [ game.home_college_id, game.away_college_id ] : [ game.away_college_id, game.home_college_id ]
    end

    polls = season.weeks.joins(:college_week_rankings)
    polls = polls.where(number: ..(through_week_number + 1)) if through_week_number
    poll = polls.order(number: :desc).first
    new(results: results, rankings: poll ? poll.college_week_rankings.pluck(:college_id, :ranking).to_h : {},
        names: College.where(id: conferences.keys).pluck(:id, :name).to_h)
  end

  # results: [winner_id, loser_id] for each conference game played. rankings: college_id => rank (ranked teams only).
  def initialize(results:, rankings:, names:)
    @results = results
    @rankings = rankings
    @names = names
    @reasons = {}
  end

  # The ids best first. Pass only the teams racing each other (a division, or a conference without divisions).
  def order(ids)
    ids.group_by { |id| percentage(record(id)) }.sort_by { |value, _| -value }.flat_map { |_, tied| settle(tied, tied) }
  end

  # Why `ahead` is listed right above `behind` when their conference records are level; nil when they aren't. Only for
  # neighbors in a list `order` returned.
  def reason(ahead, behind) = @reasons[[ ahead, behind ]]

  # A sentence for the hosts about two neighbors on the same conference record; nil when they aren't.
  def note(ahead, behind)
    found = reason(ahead, behind) or return nil

    a, b = @names.values_at(ahead, behind)
    others = @names.values_at(*(found.tied - [ ahead, behind ]))
    level = others.any? ? " (level on conference record with #{others.sort.to_sentence} too)" : ""
    case found.step
    when :head_to_head
      "#{a} is ahead of #{b}#{level} on #{found.among.size == 2 ? 'a head-to-head win' : "record in the games among the tied teams (#{found.ahead} to #{found.behind})"}"
    when :common_opponents
      "#{a} is ahead of #{b}#{level} on record against their common conference opponents (#{found.ahead} to #{found.behind})"
    when :ranking
      "#{a} is ahead of #{b}#{level} on national ranking (#{found.ahead} to #{found.behind}), the last tiebreaker"
    else
      "#{a} and #{b}#{level} are level through every tiebreaker so far: call it a tie, neither holds the edge"
    end
  end

  # [wins, losses] in the conference, against `opponents` only when given.
  def record(id, opponents = nil)
    [ @results.count { |winner, loser| winner == id && (opponents.nil? || opponents.include?(loser)) },
      @results.count { |winner, loser| loser == id && (opponents.nil? || opponents.include?(winner)) } ]
  end

  private

  def settle(teams, tied)
    return teams if teams.size < 2

    steps(teams).each do |step, values, texts|
      groups = teams.group_by { |id| values[id] }
      next if groups.size < 2

      settled = groups.sort_by { |value, _| -value }.map { |_, group| settle(group, tied) }
      settled.each_cons(2) do |above, below|
        a, b = above.last, below.first
        @reasons[[ a, b ]] = Reason.new(step, texts[a], texts[b], tied, teams)
      end
      return settled.flatten
    end

    teams.sort_by { |id| @names[id].to_s }.tap do |sorted|
      sorted.each_cons(2) { |a, b| @reasons[[ a, b ]] = Reason.new(:unresolved, nil, nil, tied, teams) }
    end
  end

  # Lazily: [step, id => value (higher is better), id => how it's said].
  def steps(teams)
    Enumerator.new do |list|
      list << [ :head_to_head, *against(teams, teams) ] if teams.combination(2).all? { |a, b| opponents(a).include?(b) }
      common = teams.map { |id| opponents(id) }.reduce(:&) - teams
      list << [ :common_opponents, *against(teams, common) ] if common.any?
      list << [ :ranking, teams.index_with { |id| -(@rankings[id] || 1000) },
                teams.index_with { |id| @rankings[id] ? "No. #{@rankings[id]}" : "unranked" } ]
    end
  end

  def against(teams, opponents)
    records = teams.index_with { |id| record(id, opponents) }
    [ records.transform_values { |value| percentage(value) }, records.transform_values { |value| value.join("-") } ]
  end

  def opponents(id) = @results.filter_map { |winner, loser| winner == id ? loser : (winner if loser == id) }.uniq

  def percentage((wins, losses)) = (wins + losses).zero? ? 0r : Rational(wins, wins + losses)
end
