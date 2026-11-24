# The season's 12-team College Football Playoff bracket, read from the games on the schedule rather than projected:
# the first-round hosts are seeds 5-8 and their visitors 9-12 (8 hosts 9, ..., 5 hosts 12), and the four teams that
# reach the quarterfinals without a first-round game are the byes, 1-4. Order within each group comes from the final
# CFP rankings (the first postseason week's). The rounds after that follow CfpRankingsRevealSerializer::RULES.
#
# The shows use it to say where a game leads ("the winner plays the LSU/USC winner in the semifinals"), which teams are
# still alive, and when two of our teams could meet, so hosts never have to work the bracket out for themselves.
class CfpBracket
  ROUNDS = %w[first_round quarterfinal semifinal championship].freeze
  ROUND_NAMES = {
    "first_round" => "first round", "quarterfinal" => "quarterfinals",
    "semifinal" => "semifinals", "championship" => "national championship game"
  }.freeze
  QUARTERFINALS = CfpRankingsRevealSerializer::QUARTERFINALS
  # Each semifinal pairs two quarterfinal sides, named by their bye seed.
  SEMIFINAL_SIDES = [ [ 1, 4 ], [ 2, 3 ] ].freeze

  # `before_week:` only counts results from earlier weeks, so a preview of week N doesn't know who won that week.
  def initialize(season, games: nil, before_week: nil)
    @season = season
    @games = games
    @before_week = before_week
  end

  # Only once the whole first round is on the schedule and the final rankings are saved.
  def available? = seeds.size == 12

  def seed_of(college_id) = seeds.key(college_id)

  def name(college_id) = names[college_id]

  def round_name(round) = ROUND_NAMES.fetch(round.to_s, round.to_s.tr("_", " "))

  # The CFP games of a round, oldest first.
  def games_in(round) = cfp_games.select { |game| game.cfp_round == round }

  def eliminated?(college_id)
    cfp_games.any? { |game| participant?(game, college_id) && winner_of(game) && winner_of(game) != college_id }
  end

  # Seeds still alive, in seed order.
  def alive_ids = seeds.sort.map(&:last).reject { |id| eliminated?(id) }

  # The winner of a played game, or nil.
  def winner_of(game)
    return nil if @before_week && game.week.number >= @before_week

    scores = game.college_game_stats.to_h { |stat| [ stat.college_id, stat.final_score ] }
    home = scores[game.home_college_id]
    away = scores[game.away_college_id]
    return nil unless home && away && home != away

    home > away ? game.home_college_id : game.away_college_id
  end

  # Where this game's winner goes: { round: "semifinal", against: "the LSU vs USC winner" } (or a team name once that
  # side is settled). Nil for the title game, or when the bracket can't be read.
  def next_for(game)
    return nil unless available? && game.cfp_round.present?

    next_round = ROUNDS[ROUNDS.index(game.cfp_round).to_i + 1]
    return nil if game.cfp_round == "championship" || next_round.nil?

    anchor = anchor_seed(seed_of(game.home_college_id) || seed_of(game.away_college_id))
    return nil unless anchor

    { round: next_round, against: opponent_text(next_round, anchor) }
  end

  # The round in which two teams in the field could meet ("quarterfinal", "semifinal", "championship"), or nil when
  # one of them isn't in the field or is already out.
  def meeting_round(id_a, id_b)
    a = seed_of(id_a)
    b = seed_of(id_b)
    return nil unless a && b && !eliminated?(id_a) && !eliminated?(id_b)
    return "quarterfinal" if anchor_seed(a) == anchor_seed(b)
    return "semifinal" if half(a) == half(b)

    "championship"
  end

  # Every earlier game between two teams this season, oldest first: "UL Monroe won 31-17 in Week 15".
  def earlier_meetings(id_a, id_b)
    all_games.select { |game| [ game.home_college_id, game.away_college_id ].sort == [ id_a, id_b ].sort }
             .sort_by { |game| game.week.number }.filter_map do |game|
      winner = winner_of(game)
      next unless winner

      scores = game.college_game_stats.map(&:final_score).compact.sort.reverse
      "#{name(winner)} won #{scores.join('-')} in #{meeting_label(game, winner)}"
    end
  end

  private

  def meeting_label(game, winner)
    return "the #{game.bowl_name}" if game.bowl_name.present?
    return "Week #{game.week.number}" unless game.week.conference_championship

    conference = @season.college_seasons.find_by(college_id: winner)&.conference
    "the #{CfpRankingsRevealSerializer.conference_name(conference)} Championship Game"
  end

  # The quarterfinal side a seed is on, named by its bye seed (1-4).
  def anchor_seed(seed)
    return nil unless seed
    return seed if seed <= 4

    QUARTERFINALS.find { |_, pair| pair.include?(seed) }&.first
  end

  def half(seed) = SEMIFINAL_SIDES.index { |side| side.include?(anchor_seed(seed)) }

  # Who waits in `round` for the side anchored at `anchor`.
  def opponent_text(round, anchor)
    case round
    when "quarterfinal"
      name(seeds[anchor])
    when "semifinal"
      other = SEMIFINAL_SIDES.find { |side| side.include?(anchor) }.find { |s| s != anchor }
      side_text(quarterfinal_ids(other))
    when "championship"
      other_half = SEMIFINAL_SIDES.find { |side| !side.include?(anchor) }
      side_text(other_half.flat_map { |s| quarterfinal_ids(s) })
    end
  end

  # The teams still alive on the quarterfinal side anchored at a bye seed.
  def quarterfinal_ids(anchor)
    pair = QUARTERFINALS.find { |seed, _| seed == anchor }.last
    [ anchor, *pair ].filter_map { |s| seeds[s] }.reject { |id| eliminated?(id) }
  end

  def side_text(ids)
    return "TBD" if ids.empty?
    return name(ids.first) if ids.size == 1

    "the winner of #{ids.map { |id| name(id) }.join(' vs ')}"
  end

  def participant?(game, college_id) = [ game.home_college_id, game.away_college_id ].include?(college_id)

  def seeds
    @seeds ||= begin
      first_round = games_in("first_round")
      quarterfinals = games_in("quarterfinal")
      if first_round.size == 4 && quarterfinals.size == 4
        played_first = first_round.flat_map { |game| [ game.home_college_id, game.away_college_id ] }
        byes = quarterfinals.flat_map { |game| [ game.home_college_id, game.away_college_id ] } - played_first
        hosts = first_round.map(&:home_college_id)
        if byes.size == 4 && ranks.any?
          result = {}
          by_rank(byes).each_with_index { |id, i| result[i + 1] = id }
          by_rank(hosts).each_with_index do |id, i|
            seed = i + 5
            result[seed] = id
            result[17 - seed] = first_round.find { |game| game.home_college_id == id }.away_college_id
          end
          result
        else
          {}
        end
      else
        {}
      end
    end
  end

  def by_rank(ids) = ids.sort_by { |id| ranks[id] || 99 }

  def ranks
    @ranks ||= begin
      final_week = @season.weeks.where(post_season: true).order(:number).first
      CfpRankingsRevealSerializer.cfp_order(final_week).each_with_index.to_h { |id, i| [ id, i + 1 ] }
    end
  end

  def cfp_games = @cfp_games ||= all_games.select { |game| game.cfp_round.present? }.sort_by { |game| [ game.week.number, game.id ] }

  def all_games
    @all_games ||= @games || Game.where(week_id: @season.week_ids).includes(:week, :college_game_stats).to_a
  end

  def names
    @names ||= College.where(id: all_games.flat_map { |g| [ g.home_college_id, g.away_college_id ] }.uniq).pluck(:id, :name).to_h
  end
end
