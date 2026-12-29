# The source data for the CFP Rankings Reveal show: one release of the College Football Playoff committee's Top 25
# (the poll entering `week_number`, so it reflects every game before that week) and everything the hosts need to react
# to it: each ranked team's full résumé judged against THIS release (a quality win is a win over a team ranked now, as
# the committee judges it), the movement since the last release, the media poll for comparison (when there is one, see media_poll?), the 12-team field and
# bracket if the season ended today, the bubble, the chair's explanations of the closest calls, and the week ahead.
#
# Nothing after the release leaks in: results stop at the week before it, and the week's own games are listed as
# matchups only, so a back-dated episode is written as if they hadn't been played.
#
# The playoff rules are the user's in-game ones (see RULES): the champions of the four power conferences and the
# highest-ranked team (champion or not) from the other six get in automatically, seven at-large teams fill the rest, the four
# highest-ranked teams get the byes, and an automatic qualifier ranked outside the top 12 is seeded at the bottom.
# Before the power conferences' title games are played, each one's highest-ranked team stands in for its champion, as
# a projected bracket does.
class CfpRankingsRevealSerializer
  CFP_FIRST_WEEK = LeagueSync::CFP_FIRST_WEEK
  POWER_CONFERENCES = [ "ACC", "Big Ten", "Big 12", "SEC" ].freeze
  GROUP_CONFERENCES = [ "AAC", "Conference USA", "MAC", "Mountain West", "Pac 12", "Sun Belt" ].freeze
  CONFERENCE_NAMES = { "AAC" => "American", "Pac 12" => "Pac-12" }.freeze
  FIELD_SIZE = 12
  BUBBLE_SIZE = 4
  MEDIA_GAP = 3 # spots between the committee and the media poll worth talking about
  BIG_MOVE = 3
  SOS_GAP = 15 # national spots between two schedules before one counts as tougher
  FEATURED_GAMES = 5 # week-ahead games the hosts talk through; the rest are listed in a line
  POLL_SIZE = 25

  # Chair of the selection committee and the ESPN host who interviews him after each release.
  CHAIR = "Hunter Yurachek".freeze
  INTERVIEWER = "Rece Davis".freeze

  RULES = [
    "The playoff field is 12 teams.",
    "Automatic bids: the conference champions of the ACC, Big Ten, Big 12 and SEC, plus the highest-ranked team from the " \
    "American, Conference USA, the MAC, the Mountain West, the Pac-12 and the Sun Belt (it does not have to be a " \
    "conference champion). The other seven spots are at-large bids for the highest-ranked remaining teams.",
    "The four highest-ranked teams in the field are seeded 1, 2, 3 and 4 and get first-round byes. A conference title " \
    "is not required for a bye.",
    "The remaining teams are seeded by their ranking. An automatic qualifier ranked outside the top 12 is seeded at the " \
    "bottom of the field in rank order, which bumps the lowest-ranked at-large team out.",
    "First round, on the higher seed's campus: 5 hosts 12, 6 hosts 11, 7 hosts 10, 8 hosts 9.",
    "Quarterfinals: 1 plays the 8/9 winner, 2 plays the 7/10 winner, 3 plays the 6/11 winner, 4 plays the 5/12 winner.",
    "Semifinals: the 1 and 4 sides of the bracket meet, and the 2 and 3 sides meet."
  ].freeze

  FIRST_ROUND = [ [ 5, 12 ], [ 6, 11 ], [ 7, 10 ], [ 8, 9 ] ].freeze
  QUARTERFINALS = [ [ 1, [ 8, 9 ] ], [ 2, [ 7, 10 ] ], [ 3, [ 6, 11 ] ], [ 4, [ 5, 12 ] ] ].freeze

  def initialize(season, week_number)
    @season = season
    @week = season.weeks.find_by!(number: week_number)
  end

  attr_reader :week

  def self.conference_name(conference) = CONFERENCE_NAMES.fetch(conference, conference)

  # A release is a week whose CFP Top 25 differs from the week before it (the API repeats the last release on a week
  # when none came out, such as conference championship week after the Army-Navy week).
  def self.release?(season, week_number)
    return false if week_number < CFP_FIRST_WEEK

    current = cfp_order(season.weeks.find_by(number: week_number))
    current.any? && current != cfp_order(season.weeks.find_by(number: week_number - 1))
  end

  # What a release is called: its own week, plus every later week it carried over into unchanged (no new rankings came
  # out), so it matches what the game shows in those weeks: "Week 14 & Conference Championship". The final rankings
  # are just "Final Rankings".
  def self.release_label(season, week_number)
    week = season.weeks.find_by(number: week_number)
    return "Final Rankings" if week&.post_season

    order = cfp_order(week)
    last = week
    while (following = season.weeks.find_by(number: last.number + 1)) && !following.post_season && order.any? && cfp_order(following) == order
      last = following
    end
    labels = [ week, last ].uniq.map { |w| Podcast::PreviewWeek.label(w) }
    last.number - week.number > 1 ? labels.join(" through ") : labels.join(" & ")
  end

  # The CFP Top 25 for a week as college ids in rank order (empty before CFP_FIRST_WEEK or when none is saved).
  def self.cfp_order(week)
    return [] unless week && week.number >= CFP_FIRST_WEEK

    playoff = week.poll_rankings.where(poll: "playoff").order(:ranking).pluck(:college_id)
    playoff.presence || week.college_week_rankings.order(:ranking).pluck(:college_id)
  end

  def as_json(*)
    raise ArgumentError, "No CFP rankings are saved for #{label}" if cfp_ranks.empty?

    {
      season: { id: @season.id, year: @season.year },
      week: { number: @week.number, label: label, final: final?, debut: debut?, conference_championship_played: conference_titles_played? },
      chair: CHAIR,
      interviewer: INTERVIEWER,
      rules: RULES,
      previous_label: previous_week && self.class.cfp_order(previous_week).any? ? week_label(previous_week) : nil,
      rankings: ranked_ids.map { |id| team_json(id) },
      coached: coached_ids.map { |id| team_json(id) },
      our_teams: coached_ids.map { |id| bubble_team(id) },
      movers: movers,
      media_poll: media_poll?,
      media_gaps: media_gaps,
      head_to_head: head_to_head,
      field: field_json,
      playoff_history: playoff_history,
      bubble: bubble_json,
      group_race: group_race,
      title_games: conference_titles_played? ? title_game_results : [],
      chair_remarks: chair_remarks,
      week_ahead: final? ? [] : week_ahead
    }
  end

  # Whether this release has a media poll from the same week to compare with; without one, nothing in the show may
  # mention a media poll. Dynasty API's one Top 25 becomes the CFP poll at CFP_FIRST_WEEK, so its seasons have none. An
  # earlier week's poll isn't used: games were played in between, so a gap could just be a win or a loss.
  # A partly saved poll doesn't count: its missing teams would read as unranked.
  def media_poll?
    return @media_poll if defined?(@media_poll)

    @media_poll = @week.poll_rankings.where(poll: "media").count >= POLL_SIZE
  end

  private

  # ---- the release ----------------------------------------------------------------

  def label = week_label(@week)

  def week_label(week) = Podcast::PreviewWeek.label(week)

  # The final rankings: the first postseason week's, set after the conference title games.
  def final? = @week.post_season

  # The first CFP release of the season: nothing to move from.
  def debut? = previous_week.nil? || self.class.cfp_order(previous_week).empty?

  def previous_week
    @previous_week ||= @season.weeks.find_by(number: @week.number - 1)
  end

  def cfp_ranks
    @cfp_ranks ||= self.class.cfp_order(@week).each_with_index.to_h { |id, index| [ id, index + 1 ] }
  end

  def ranked_ids = cfp_ranks.keys

  def previous_ranks
    @previous_ranks ||= self.class.cfp_order(previous_week).each_with_index.to_h { |id, index| [ id, index + 1 ] }
  end

  def media_ranks
    @media_ranks ||= media_poll? ? @week.poll_rankings.where(poll: "media").pluck(:college_id, :ranking).to_h : {}
  end

  def rank_of(id) = cfp_ranks[id]

  # ---- teams, games and records ---------------------------------------------------------

  def college_seasons
    @college_seasons ||= @season.college_seasons.includes(:college, :coach).index_by(&:college_id)
  end

  def name(id) = college_seasons[id]&.college&.name || College.find_by(id: id)&.name

  def conference(id) = college_seasons[id]&.conference

  def power?(id) = POWER_CONFERENCES.include?(conference(id))

  def group?(id) = GROUP_CONFERENCES.include?(conference(id))

  def coached_ids
    @coached_ids ||= college_seasons.values.select(&:coach_id).sort_by { |cs| [ rank_of(cs.college_id) || 99, cs.college.name ] }.map(&:college_id)
  end

  def games
    @games ||= Game.joins(:week).where(weeks: { season_id: @season.id })
                   .includes(:week, :college_game_stats).order("weeks.number")
                   .to_a
  end

  def score(game, id) = game.college_game_stats.find { |stat| stat.college_id == id }&.final_score

  # Played before this release: both scores in, from an earlier week.
  def results
    @results ||= games.select { |g| g.week.number < @week.number && score(g, g.home_college_id) && score(g, g.away_college_id) }
  end

  def results_for(id) = results.select { |g| [ g.home_college_id, g.away_college_id ].include?(id) }

  def upcoming_for(id)
    games.select { |g| g.week.number >= @week.number && [ g.home_college_id, g.away_college_id ].include?(id) }
  end

  def records
    @records ||= results.each_with_object(Hash.new { |h, k| h[k] = { wins: 0, losses: 0, conf_wins: 0, conf_losses: 0 } }) do |game, memo|
      home = score(game, game.home_college_id)
      away = score(game, game.away_college_id)
      next if home == away

      winner, loser = home > away ? [ game.home_college_id, game.away_college_id ] : [ game.away_college_id, game.home_college_id ]
      memo[winner][:wins] += 1
      memo[loser][:losses] += 1
      next unless conference_game?(game)

      memo[winner][:conf_wins] += 1
      memo[loser][:conf_losses] += 1
    end
  end

  def conference_game?(game)
    return false if game.week.post_season || game.week.conference_championship

    conf = conference(game.home_college_id)
    conf.present? && conf != "Independent" && conf == conference(game.away_college_id)
  end

  def record(id) = "#{records[id][:wins]}-#{records[id][:losses]}"

  def win_pct(id)
    rec = records[id]
    total = rec[:wins] + rec[:losses]
    total.zero? ? 0.0 : rec[:wins].to_f / total
  end

  def site(game, id)
    return "neutral site" if game.week.post_season || game.week.conference_championship

    game.home_college_id == id ? "home" : "away"
  end

  def opponent(game, id) = game.home_college_id == id ? game.away_college_id : game.home_college_id

  def won?(game, id) = score(game, id) > score(game, opponent(game, id))

  # ---- résumés ----------------------------------------------------------------------

  def resume(id)
    @resumes ||= {}
    @resumes[id] ||= begin
      played = results_for(id).map { |game| result_json(game, id) }
      wins = played.select { |g| g[:result] == "W" }
      losses = played.select { |g| g[:result] == "L" }
      opponents = results_for(id).map { |g| opponent(g, id) }
      {
        games: played,
        top_10_wins: wins.count { |g| g[:opponent_rank]&.<=(10) },
        top_25_wins: wins.count { |g| g[:opponent_rank] },
        winning_record_wins: wins.count { |g| win_pct(g[:opponent_id]) > 0.5 },
        quality_losses: losses.select { |g| g[:opponent_rank] }.map { |g| loss_label(g) },
        bad_losses: losses.select { |g| bad_loss?(g) }.map { |g| loss_label(g) },
        best_win: wins.select { |g| g[:opponent_rank] }.min_by { |g| g[:opponent_rank] }&.then { |g| "#{g[:score]} over No. #{g[:opponent_rank]} #{g[:opponent]}" } ||
                  wins.max_by { |g| win_pct(g[:opponent_id]) }&.then { |g| "#{g[:score]} over #{g[:opponent]} (#{g[:opponent_record]}, unranked)" },
        fcs_games: played.count { |g| g[:opponent_conference] == "FCS" },
        power_opponents: opponents.count { |o| power?(o) },
        opponents_win_pct: opponents.empty? ? 0.0 : (opponents.sum { |o| win_pct(o) } / opponents.size).round(3),
        average_margin: played.empty? ? 0.0 : (played.sum { |g| g[:margin] }.to_f / played.size).round(1),
        head_to_head: {} # filled by head_to_head pairs
      }
    end
  end

  def result_json(game, id)
    opp = opponent(game, id)
    mine = score(game, id)
    theirs = score(game, opp)
    {
      week: week_label(game.week),
      opponent_id: opp,
      opponent: name(opp),
      opponent_conference: conference(opp),
      opponent_rank: rank_of(opp),
      opponent_record: record(opp),
      site: site(game, id),
      result: mine > theirs ? "W" : "L",
      score: mine > theirs ? "#{mine}-#{theirs}" : "#{theirs}-#{mine}",
      margin: mine - theirs,
      conference_title_game: game.week.conference_championship
    }
  end

  # A loss to a team outside this release's Top 25 that has a .500 or worse record.
  def bad_loss?(game) = game[:result] == "L" && game[:opponent_rank].nil? && win_pct(game[:opponent_id]) <= 0.5

  def loss_label(game)
    who = game[:opponent_rank] ? "No. #{game[:opponent_rank]} #{game[:opponent]}" : "#{game[:opponent]} (#{game[:opponent_record]}, unranked)"
    "#{game[:score]} to #{who} (#{game[:site]}, #{game[:week]})"
  end

  # Stat ranks are national (every FBS team), not within the Top 25: "25th of 25" could be a middling schedule or one of
  # the softest in the country. Ties share a rank.
  def national_ids = @national_ids ||= college_seasons.keys.reject { |id| conference(id) == "FCS" || resume(id)[:games].empty? }

  def national_rank(stat, id)
    @national_values ||= Hash.new { |h, key| h[key] = national_ids.map { |team| resume(team)[key] } }
    return nil unless national_ids.include?(id)

    @national_values[stat].count { |value| value > resume(id)[stat] } + 1
  end

  # Strength of schedule, by opponents' combined winning percentage (1 = toughest).
  def sos_rank(id) = national_rank(:opponents_win_pct, id)

  # Average margin of victory (1 = best).
  def margin_rank(id) = national_rank(:average_margin, id)

  def team_json(id)
    cs = college_seasons[id]
    res = resume(id)
    {
      id: id,
      name: name(id),
      rank: rank_of(id),
      previous_rank: previous_ranks[id],
      media_rank: media_ranks[id],
      conference: self.class.conference_name(conference(id)),
      division: cs&.division,
      power_conference: power?(id),
      record: record(id),
      conference_record: "#{records[id][:conf_wins]}-#{records[id][:conf_losses]}",
      coach: cs&.coach&.name,
      coached_by_us: cs&.coach_id.present?,
      field_status: field_status(id),
      seed: seeds.key(id),
      resume: res.except(:head_to_head).merge(sos_rank: sos_rank(id), margin_rank: margin_rank(id), national_teams: national_ids.size),
      remaining: upcoming_for(id).map { |game| upcoming_json(game, id) }
    }
  end

  def upcoming_json(game, id)
    opp = opponent(game, id)
    { week: week_label(game.week), opponent: name(opp), opponent_rank: rank_of(opp), opponent_record: record(opp), site: site(game, id),
      conference_title_game: game.week.conference_championship }
  end

  # ---- movement ---------------------------------------------------------------------

  def movers
    return { risers: [], fallers: [], new: [], dropped: [] } if debut?

    moves = ranked_ids.filter_map do |id|
      next unless previous_ranks[id]

      { name: name(id), rank: rank_of(id), previous_rank: previous_ranks[id], change: previous_ranks[id] - rank_of(id), last_week: last_week_results(id) }
    end
    {
      risers: moves.select { |m| m[:change] >= BIG_MOVE }.sort_by { |m| -m[:change] },
      fallers: moves.select { |m| m[:change] <= -BIG_MOVE }.sort_by { |m| m[:change] },
      new: (ranked_ids - previous_ranks.keys).map { |id| { name: name(id), rank: rank_of(id), last_week: last_week_results(id) } },
      dropped: (previous_ranks.keys - ranked_ids).map { |id| { name: name(id), previous_rank: previous_ranks[id], record: record(id), last_week: last_week_results(id) } }
    }
  end

  def last_week_results(id)
    results_for(id).select { |game| game.week.number == @week.number - 1 }.map { |game| result_json(game, id) }
  end

  # Where the committee and the same week's media poll differ.
  def media_gaps
    return [] if media_ranks.empty?

    gaps = ranked_ids.filter_map do |id|
      media = media_ranks[id]
      next { name: name(id), cfp: rank_of(id), media: nil, note: "ranked by the committee, unranked in the media poll" } unless media
      next if (media - rank_of(id)).abs < MEDIA_GAP

      { name: name(id), cfp: rank_of(id), media: media, note: media > rank_of(id) ? "committee higher" : "committee lower" }
    end
    gaps + (media_ranks.keys - ranked_ids).map { |id| { name: name(id), cfp: nil, media: media_ranks[id], note: "in the media poll, left out by the committee" } }
  end

  # Every pair of ranked teams that played, where the loser is ranked above the winner.
  def head_to_head
    results.filter_map do |game|
      winner = won?(game, game.home_college_id) ? game.home_college_id : game.away_college_id
      loser = opponent(game, winner)
      next unless rank_of(winner) && rank_of(loser) && rank_of(loser) < rank_of(winner)

      { winner: name(winner), winner_rank: rank_of(winner), loser: name(loser), loser_rank: rank_of(loser),
        score: result_json(game, winner)[:score], week: week_label(game.week), site: site(game, winner) }
    end
  end

  # ---- the field ---------------------------------------------------------------------

  def conference_titles_played?
    title_week = @season.weeks.find_by(conference_championship: true)
    title_week.present? && title_week.number < @week.number
  end

  # Winner of each conference's title game, when it's been played before this release.
  def champions
    @champions ||= results.select { |g| g.week.conference_championship }.each_with_object({}) do |game, memo|
      winner = won?(game, game.home_college_id) ? game.home_college_id : game.away_college_id
      memo[conference(winner)] = winner
    end
  end

  # conference => college_id for each automatic bid: a power conference's champion once the title games are played,
  # else its highest-ranked team; the other six conferences' bid always goes to their highest-ranked team.
  def automatic_bids
    @automatic_bids ||= begin
      bids = POWER_CONFERENCES.to_h do |conf|
        holder = conference_titles_played? ? champions[conf] : ranked_ids.find { |id| conference(id) == conf }
        [ conf, holder ]
      end
      bids["Group of Six"] = ranked_ids.find { |id| group?(id) }
      bids.compact
    end
  end

  def field_ids
    @field_ids ||= begin
      auto = automatic_bids.values.uniq
      at_large = ranked_ids.reject { |id| auto.include?(id) }.first(FIELD_SIZE - auto.size)
      (auto + at_large).sort_by { |id| rank_of(id) || 99 }
    end
  end

  def seeds = @seeds ||= field_ids.each_with_index.to_h { |id, i| [ i + 1, id ] }

  def at_large_ids = field_ids - automatic_bids.values

  def field_status(id)
    return nil unless field_ids.include?(id)

    conf = automatic_bids.key(id)
    return "at-large" unless conf
    return "automatic bid (#{bid_label(conf)})" if conf == "Group of Six" || !projected_bid?(conf)

    "projected automatic bid (#{bid_label(conf)})"
  end

  # A power conference's bid before its title game is played: nobody holds it yet, its highest-ranked team only stands
  # in for the champion in the if-the-season-ended-today bracket.
  def projected_bid?(conf) = conf != "Group of Six" && !conference_titles_played?

  def bid_label(conf)
    return "highest-ranked team outside the power conferences" if conf == "Group of Six"

    name = self.class.conference_name(conf)
    conference_titles_played? ? "#{name} champion" : "#{name}'s highest-ranked team; the bid goes to whoever wins the #{name} title game"
  end

  def seed_line(seed)
    id = seeds[seed]
    id && { seed: seed, name: name(id), rank: rank_of(id), record: record(id), bid: field_status(id) }
  end

  def field_json
    {
      projected: !conference_titles_played?,
      seeds: seeds.keys.map { |s| seed_line(s) },
      automatic_bids: automatic_bids.map { |conf, id| { bid: bid_label(conf), projected: projected_bid?(conf), name: name(id), rank: rank_of(id), record: record(id) } },
      byes: (1..4).filter_map { |s| seed_line(s) },
      first_round: FIRST_ROUND.map do |high, low|
        { home: seed_line(high), away: seed_line(low), meeting: meeting(seeds[high], seeds[low]), next_opponent: seed_line(quarterfinal_seed_for(high)) }
      end,
      quarterfinals: QUARTERFINALS.map do |seed, (a, b)|
        rematches = [ a, b ].filter_map { |other| meeting(seeds[seed], seeds[other]) && "#{name(seeds[other])}: #{meeting(seeds[seed], seeds[other])}" }
        { waiting: seed_line(seed), winner_of: "#{a}/#{b}", possible_rematches: rematches }
      end,
      semifinals: [ "1 side (1 vs 8/9 winner) meets 4 side (4 vs 5/12 winner)", "2 side (2 vs 7/10 winner) meets 3 side (3 vs 6/11 winner)" ],
      bumped: ranked_ids.first(FIELD_SIZE).reject { |id| field_ids.include?(id) }.map { |id| { name: name(id), rank: rank_of(id), record: record(id) } },
      seeded_below_rank: field_ids.select { |id| (rank_of(id) || 99) > FIELD_SIZE }.map { |id| { name: name(id), rank: rank_of(id), bid: field_status(id) } }
    }
  end

  # Playoff and conference title games in earlier seasons between two teams in this field ("Marshall beat UL Monroe 21-7
  # in the 2028 national championship game"), with where the bracket could bring them together again.
  def playoff_history
    earlier = Game.joins(week: :season).where(seasons: { dynasty_id: @season.dynasty_id }).where("seasons.year < ?", @season.year)
                  .where("games.cfp_round IS NOT NULL OR weeks.conference_championship")
                  .where(home_college_id: field_ids, away_college_id: field_ids)
                  .includes(:college_game_stats, week: :season).order("seasons.year DESC, weeks.number DESC")
    earlier.filter_map do |game|
      home, away = game.home_college_id, game.away_college_id
      next unless score(game, home) && score(game, away)

      winner, loser = won?(game, home) ? [ home, away ] : [ away, home ]
      event = game.cfp_round ? CfpBracket::ROUND_NAMES.fetch(game.cfp_round).sub("quarterfinals", "playoff quarterfinals").sub("semifinals", "playoff semifinals").sub("first round", "playoff first round") : "conference title game"
      { text: "#{name(winner)} beat #{name(loser)} #{score(game, winner)}-#{score(game, loser)} in the #{game.week.season.year} #{event}",
        could_meet: "the #{possible_round(seeds.key(home), seeds.key(away))}" }
    end
  end

  # The round in which two seeds could first meet in this bracket.
  def possible_round(one, two)
    side = ->(seed) { QUARTERFINALS.find { |bye, pair| bye == seed || pair.include?(seed) }.first }
    return "first round" if FIRST_ROUND.include?([ one, two ].sort)
    return "quarterfinals" if side.call(one) == side.call(two)

    CfpBracket::SEMIFINAL_SIDES.include?([ side.call(one), side.call(two) ].sort) ? "semifinals" : "national championship game"
  end

  # The bye seed that plays this first-round game's winner in the quarterfinal.
  def quarterfinal_seed_for(first_round_seed) = QUARTERFINALS.find { |_, pair| pair.include?(first_round_seed) }.first

  # The regular-season meeting between two teams before this release ("Washington won 41-26 at Oregon in Week 10"), or
  # nil when they haven't played.
  def meeting(a, b)
    return nil unless a && b

    game = results.find { |g| [ g.home_college_id, g.away_college_id ].sort == [ a, b ].sort }
    return nil unless game

    winner = won?(game, a) ? a : b
    loser = opponent(game, winner)
    where = case site(game, winner)
    when "home" then "at home"
    when "away" then "at #{name(loser)}"
    else "at a neutral site"
    end
    "#{name(winner)} won #{result_json(game, winner)[:score]} #{where} in #{week_label(game.week)}"
  end

  # ---- the bubble --------------------------------------------------------------------

  def last_in_ids = at_large_ids.sort_by { |id| rank_of(id) }.last(BUBBLE_SIZE).reverse

  def first_out_ids = (ranked_ids - field_ids).first(BUBBLE_SIZE)

  def bubble_json
    { last_four_in: last_in_ids.map { |id| bubble_team(id) }, first_four_out: first_out_ids.map { |id| bubble_team(id) } }
  end

  def bubble_team(id)
    res = resume(id)
    { name: name(id), rank: rank_of(id), record: record(id), conference: self.class.conference_name(conference(id)),
      coach: (college_seasons[id]&.coach&.name), seed: seeds.key(id), field_status: field_status(id),
      line: (if last_in_ids.include?(id) then "one of the last four in" elsif first_out_ids.include?(id) then "one of the first four out" end),
      best_win: res[:best_win], top_25_wins: res[:top_25_wins], top_10_wins: res[:top_10_wins], sos_rank: sos_rank(id), losses: res[:quality_losses] + res[:bad_losses].map { |loss| "#{loss} (BAD LOSS)" } + other_losses(id),
      remaining: upcoming_for(id).map { |game| upcoming_json(game, id) } }
  end

  def other_losses(id)
    res = resume(id)
    res[:games].select { |g| g[:result] == "L" && !g[:opponent_rank] && !bad_loss?(g) }.map do |g|
      upset = power?(id) && !power?(g[:opponent_id]) ? " (UPSET: a team from outside the power conferences beat them)" : ""
      "#{loss_label(g)}#{upset}"
    end
  end

  # The race for the one automatic bid outside the power conferences.
  def group_race
    ranked_ids.select { |id| group?(id) }.map do |id|
      { name: name(id), rank: rank_of(id), record: record(id), conference: self.class.conference_name(conference(id)),
        holds_bid: automatic_bids["Group of Six"] == id, in_field: field_ids.include?(id),
        title_games_set: games.any? { |game| game.week.conference_championship }, title_game: title_game_for(id) }
    end
  end

  # Every conference title game played before this release: who won, and where it left both teams. Only the four
  # power-conference title games hand out a bid; losing one does not knock a team out if it is still high enough.
  def title_game_results
    results.select { |g| g.week.conference_championship }.map do |game|
      winner = won?(game, game.home_college_id) ? game.home_college_id : game.away_college_id
      loser = opponent(game, winner)
      conf = conference(winner)
      { conference: self.class.conference_name(conf), power: POWER_CONFERENCES.include?(conf), score: result_json(game, winner)[:score],
        winner: title_game_team(winner), loser: title_game_team(loser) }
    end.sort_by { |g| [ g[:power] ? 0 : 1, g[:winner][:rank] || 99 ] }
  end

  def title_game_team(id)
    seed = seeds.key(id)
    { name: name(id), rank: rank_of(id), record: record(id), seed: seed, bid: field_status(id) }
  end

  def title_game_for(id)
    game = games.find { |g| g.week.conference_championship && [ g.home_college_id, g.away_college_id ].include?(id) }
    return nil unless game

    opp = opponent(game, id)
    played = conference_titles_played? && score(game, id) && score(game, opp)
    { opponent: name(opp), opponent_rank: rank_of(opp), result: (played ? result_json(game, id).slice(:result, :score) : nil) }
  end

  # ---- the chair's explanations ----------------------------------------------------------

  # The calls a committee chair gets asked about, each with the résumé factors that favor the team ranked higher and the
  # ones that favor the team ranked lower. When nothing on paper favors the higher team, the chair falls back on the
  # committee's eye test, which the hosts are told to push back on.
  def chair_remarks
    topics = []
    topics << { topic: "The No. 1 team", subject: name(ranked_ids[0]), comparison: compare(ranked_ids[0], ranked_ids[1]) }
    topics << { topic: "The last first-round bye (No. 4 over No. 5)", subject: name(ranked_ids[3]), comparison: compare(ranked_ids[3], ranked_ids[4]) } if ranked_ids.size > 4
    if last_in_ids.any? && first_out_ids.any?
      topics << { topic: "The cut line (last at-large team in over the first team out)", subject: name(last_in_ids.first),
                  comparison: compare(last_in_ids.first, first_out_ids.first) }
    end
    head_to_head.sort_by { |pair| pair[:loser_rank] }.first(3).each do |pair|
      higher = college_id_for(pair[:loser])
      lower = college_id_for(pair[:winner])
      topics << { topic: "Head-to-head: No. #{pair[:loser_rank]} #{pair[:loser]} is ranked above No. #{pair[:winner_rank]} #{pair[:winner]}, who beat them", subject: pair[:loser], comparison: compare(higher, lower) }
    end
    group = ranked_ids.select { |id| group?(id) }
    if group.size > 1
      topics << { topic: "The top team outside the power conferences", subject: name(group[0]), comparison: compare(group[0], group[1]) }
    end
    coached_ids.each do |id|
      rank = rank_of(id)
      next unless rank && rank > 1

      topics << { topic: "Where #{name(id)} landed", subject: name(id), comparison: compare(ranked_ids[rank - 2], id) }
    end
    topics.uniq { |t| [ t[:comparison][:higher], t[:comparison][:lower] ] }
  end

  # "1 (Marshall)": the count with the teams it counts, so the hosts can name them.
  def top_10_text(resume)
    beaten = resume[:games].select { |g| g[:result] == "W" && g[:opponent_rank]&.<=(10) }.map { |g| g[:opponent] }
    beaten.any? ? "#{beaten.size} (#{beaten.join(', ')})" : "0"
  end

  def college_id_for(team_name) = college_seasons.values.find { |cs| cs.college.name == team_name }&.college_id

  def compare(higher, lower)
    a = resume(higher)
    b = resume(lower)
    for_higher = []
    for_lower = []
    # Each factor reads after "<team> has ...", for either side.
    weigh = lambda do |better, worse, text|
      for_higher << text.call(higher, a, b, lower) if better
      for_lower << text.call(lower, b, a, higher) if worse
    end
    beat = ->(x, y) { results.any? { |g| [ g.home_college_id, g.away_college_id ].sort == [ x, y ].sort && won?(g, x) } }
    weigh.call(beat.call(higher, lower), beat.call(lower, higher), ->(_, _, _, other) { "beaten #{name(other)} head-to-head" })
    weigh.call(records[higher][:losses] < records[lower][:losses], records[lower][:losses] < records[higher][:losses],
               ->(id, _, _, other) { "the better record (#{both(id, record(id), other, record(other))})" })
    weigh.call(a[:top_25_wins] > b[:top_25_wins], b[:top_25_wins] > a[:top_25_wins],
               ->(id, mine, theirs, other) { "more wins over teams ranked today (#{both(id, mine[:top_25_wins], other, theirs[:top_25_wins])})" })
    weigh.call(a[:top_10_wins] > b[:top_10_wins], b[:top_10_wins] > a[:top_10_wins],
               ->(id, mine, theirs, other) { "more top-10 wins (#{both(id, top_10_text(mine), other, top_10_text(theirs))})" })
    weigh.call(sos_rank(higher).to_i < sos_rank(lower).to_i - SOS_GAP, sos_rank(lower).to_i < sos_rank(higher).to_i - SOS_GAP,
               ->(id, _, _, other) { "played the tougher schedule (#{name(id)}'s is number #{sos_rank(id)} of #{national_ids.size} teams nationally, #{name(other)}'s number #{sos_rank(other)})" })
    weigh.call(a[:bad_losses].empty? && b[:bad_losses].any?, b[:bad_losses].empty? && a[:bad_losses].any?,
               ->(_, _, theirs, other) { "no bad loss, while #{name(other)} lost #{theirs[:bad_losses].first}" })
    weigh.call(a[:power_opponents] > b[:power_opponents] + 2, b[:power_opponents] > a[:power_opponents] + 2,
               ->(id, mine, theirs, other) { "played more power-conference opponents (#{both(id, mine[:power_opponents], other, theirs[:power_opponents])})" })
    weigh.call(a[:average_margin] > b[:average_margin] + 7, b[:average_margin] > a[:average_margin] + 7,
               ->(id, mine, theirs, other) { "won more convincingly (average margin of victory #{both(id, "#{mine[:average_margin]} points (number #{margin_rank(id)} nationally)", other, "#{theirs[:average_margin]} points (number #{margin_rank(other)})")})" })
    weigh.call(conference_titles_played? && champions.value?(higher) && !champions.value?(lower),
               conference_titles_played? && champions.value?(lower) && !champions.value?(higher),
               ->(_, _, _, _) { "won its conference" })
    {
      higher: name(higher), higher_rank: rank_of(higher), lower: name(lower), lower_rank: rank_of(lower),
      favors_higher: for_higher, favors_lower: for_lower,
      # Little or nothing on paper backs the committee here: the chair leans on "the eye test" and the hosts push back.
      eye_test: for_higher.size < for_lower.size
    }
  end

  # "LSU 4, SMU 2": every number in a comparison carries its team's name, so two comparisons about the same team can't be
  # mixed up.
  def both(id, value, other, other_value) = "#{name(id)} #{value}, #{name(other)} #{other_value}"

  # ---- the week ahead ------------------------------------------------------------------

  # The games that can move the rankings before the next release, as matchups only (no results, even when they've been
  # played). Usually that's this week's; a week where few ranked teams play (the Army-Navy week) runs on into the next
  # one, since no new rankings come out in between.
  def week_ahead
    line_maker = BigGameBreakdown::LineMaker.new(@season)
    ahead = []
    @season.weeks.where(number: @week.number..).where(post_season: false).order(:number).each do |week|
      ahead.concat(week.games.filter_map { |game| ahead_game(game, week, line_maker) })
      break if ahead.count { |g| g[:away][:rank] || g[:home][:rank] } >= 4
    end
    ahead = ahead.sort_by { |g| [ g[:week_number], -g[:stakes].size, [ g[:away][:rank] || 99, g[:home][:rank] || 99 ].min ] }
    featured = ahead.max_by(FEATURED_GAMES) { |game| ahead_weight(game) }
    ahead.map { |game| game.merge(featured: featured.include?(game)) }
  end

  # How much a game is worth talking about: what it can do to the field, one of our teams in it, and whether it is
  # expected to be close. A 50-point favorite's game changes nothing.
  def ahead_weight(game)
    teams = [ game[:away], game[:home] ]
    on_the_line = (last_in_ids + first_out_ids).map { |id| name(id) }
    weight = teams.sum do |team|
      (team[:coached_by_us] ? 3 : 0) + (on_the_line.include?(team[:name]) ? 2 : 0) + (team[:seed]&.<=(4) ? 2 : 0) + (team[:seed] ? 1 : 0)
    end
    weight += 2 if teams.all? { |team| team[:rank] }
    weight += 2 if game[:upset_alert]
    weight += 4 if game[:power_title_game]
    weight -= 6 if game[:spread].to_f > 20
    weight
  end

  def ahead_game(game, week, line_maker)
    stakes = stakes_for(game, week, [ game.away_college_id, game.home_college_id ])
    return nil if stakes.empty?

    line = begin
      line_maker.call(game, week.number)
    rescue StandardError
      nil
    end
    {
      week_number: week.number, week: week_label(week),
      away: matchup_team(game.away_college_id), home: matchup_team(game.home_college_id),
      neutral: week.conference_championship || week.post_season,
      title_game: week.conference_championship ? "#{self.class.conference_name(conference(game.home_college_id))} Championship" : nil,
      line: line && line[:rated] ? line_text(game, line) : nil,
      spread: line && line[:rated] ? line[:spread].abs : nil,
      upset_alert: upset_alert(game, line),
      meeting: meeting(game.away_college_id, game.home_college_id),
      power_title_game: week.conference_championship && power?(game.home_college_id),
      stakes: stakes
    }
  end

  # A ranked team that is an underdog, or favored by less than a field goal, against a lower-ranked or unranked team.
  def upset_alert(game, line)
    return nil unless line && line[:rated]

    favorite = line[:favorite] == "home" ? game.home_college_id : game.away_college_id
    underdog = opponent(game, favorite)
    if rank_of(underdog) && (rank_of(favorite).nil? || rank_of(favorite) > rank_of(underdog))
      "No. #{rank_of(underdog)} #{name(underdog)} is the underdog"
    elsif rank_of(favorite) && line[:spread].abs < 3 && (rank_of(underdog).nil? || rank_of(underdog) > rank_of(favorite))
      "No. #{rank_of(favorite)} #{name(favorite)} is favored by less than a field goal"
    end
  end

  def matchup_team(id)
    { name: name(id), rank: rank_of(id), record: record(id), coached_by_us: college_seasons[id]&.coach_id.present?, seed: seeds.key(id) }
  end

  def line_text(game, line)
    favorite = line[:favorite] == "home" ? game.home_college_id : game.away_college_id
    spread = line[:spread].abs
    spread.zero? ? "pick'em" : "#{name(favorite)} by #{spread}"
  end

  def stakes_for(game, week, ids)
    stakes = []
    ranked = ids.select { |id| rank_of(id) }
    stakes << "ranked vs. ranked" if ranked.size == 2
    stakes << title_game_stakes(game) if week.conference_championship
    ids.each do |id|
      if seeds.key(id)&.<=(4) then stakes << "#{name(id)} is holding a first-round bye (seed #{seeds.key(id)})"
      elsif last_in_ids.include?(id) then stakes << "#{name(id)} is one of the last four in"
      elsif first_out_ids.include?(id) then stakes << "#{name(id)} is one of the first four out"
      elsif field_ids.include?(id) then stakes << "#{name(id)} is in the field (seed #{seeds.key(id)})"
      end
      if automatic_bids["Group of Six"] == id
        stakes << "#{name(id)} holds the automatic bid outside the power conferences as the highest-ranked team among them; it keeps it as long as it stays the highest-ranked, win or lose"
      elsif group?(id) && field_ids.include?(id)
        stakes << "#{name(id)} is in at-large and stays in as long as it stays inside the top 12 once the automatic bids are placed; " \
                  "winning its conference does not give it the automatic bid (that goes to the highest-ranked team outside the power conferences)"
      end
      stakes << "#{name(id)} is coached by one of our rivals" if college_seasons[id]&.coach_id
    end
    stakes << "a ranked team against an unranked opponent" if ranked.size == 1 && stakes.empty?
    stakes.uniq
  end

  # What a conference title game decides. Only the power conferences' title games hand out an automatic bid, and before
  # they're played neither team holds it; everywhere else the title is just a title, and the result counts only through
  # the rankings.
  def title_game_stakes(game)
    conf = conference(game.home_college_id)
    label = self.class.conference_name(conf)
    if POWER_CONFERENCES.include?(conf)
      "#{label} title game: the winner takes the #{label}'s automatic bid and the loser does not get it. Neither team has " \
        "the bid yet: the bracket only lists the #{label}'s highest-ranked team in that spot until this game is played"
    else
      holder = automatic_bids["Group of Six"]
      "#{label} title game: NO automatic bid is at stake. The one bid outside the power conferences goes to the " \
        "highest-ranked team among them (#{holder ? "#{name(holder)} right now" : 'nobody yet'}), conference champion or not; " \
        "this game matters for the playoff only through what it does to the rankings"
    end
  end
end
