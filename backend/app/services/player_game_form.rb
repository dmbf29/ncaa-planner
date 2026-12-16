# How a player did in his team's most recent game, for the "fresh off a big game" / "coming off a stinker" storyline
# in the preview show. Built from rows already loaded (every StudentGameStat of his this season before the game being
# previewed), so a whole roster costs no extra queries.
#
# `verdict` is "big_game", "rough_game" or nil (an ordinary day isn't a story). `season_highs` lists the stats he set
# a season high in (only once he has at least MIN_GAMES_FOR_SEASON_HIGH games, so a second game can't be "a season
# high" just by beating the first). Thresholds are deliberately plain: hosts say them out loud.
class PlayerGameForm
  MIN_GAMES_FOR_SEASON_HIGH = 3

  # bucket => [stat inside PlayerSeasonStats' bucket, label, the least that's worth calling a season high], the one
  # number a season high is about. The floor keeps a backup's 3-yard catch or a quarterback's tackle out of it.
  SEASON_HIGH_STATS = {
    passing: [ :yards, "passing yards", 200 ],
    rushing: [ :yards, "rushing yards", 75 ],
    receiving: [ :yards, "receiving yards", 75 ],
    tackles: [ :tackles, "tackles", 7 ],
    sacks: [ :sacks, "sacks", 1.5 ]
  }.freeze

  # `rows`: the player's StudentGameStat rows (game and week loaded), any order. `game_id`: his team's latest game.
  def self.call(rows, game_id:)
    new(rows, game_id).call
  end

  def initialize(rows, game_id)
    @rows = rows
    @game_id = game_id
  end

  # nil when he has no line in that game (didn't play, or recorded nothing).
  def call
    latest = @rows.find { |row| row.game_id == @game_id }
    return nil unless latest

    line = PlayerSeasonStats.from_rows([ latest ])
    return nil unless line

    { stats: line.except(:games_played), verdict: verdict(latest), season_highs: season_highs(line) }
  end

  private

  def verdict(row)
    big = big_game?(row)
    return "big_game" if big
    return "rough_game" if rough_game?(row)

    nil
  end

  def big_game?(row)
    passing_yards, passing_tds, ints = int(row.passing_yards), int(row.passing_tds), int(row.passing_interceptions)
    rushing_yards, rushing_tds = int(row.rushing_yards), int(row.rushing_tds)
    receiving_yards, receiving_tds = int(row.receiving_yards), int(row.receiving_tds)

    (passing_yards >= 300 && ints <= 1) || (passing_tds >= 4 && ints <= 1) || (passing_tds >= 3 && ints.zero?) ||
      rushing_yards >= 130 || rushing_tds >= 3 || (rushing_yards >= 100 && rushing_tds >= 2) ||
      receiving_yards >= 120 || receiving_tds >= 2 ||
      row.defense_sacks.to_f >= 2 || int(row.defense_interceptions) >= 2 || int(row.defense_tackles) >= 12 ||
      int(row.defense_touchdowns) >= 1 || int(row.defense_forced_fumbles) >= 2
  end

  # Only for the ball handlers, whose bad days show up in a box score; a quiet day on defense usually doesn't. A
  # passer's carries (scrambles, sacks in some box scores) don't count against him.
  def rough_game?(row)
    attempts, ints = int(row.passing_attempts), int(row.passing_interceptions)
    carries = attempts >= 10 ? 0 : int(row.rushing_carries)

    ints >= 3 || (attempts >= 15 && ints >= 2 && int(row.passing_tds).zero?) ||
      (attempts >= 20 && int(row.passing_yards) < 150) ||
      (carries >= 12 && int(row.rushing_yards) < carries * 3) ||
      int(row.rushing_fumbles) >= 2
  end

  def season_highs(line)
    return [] if @rows.size < MIN_GAMES_FOR_SEASON_HIGH

    earlier = @rows.reject { |row| row.game_id == @game_id }
    SEASON_HIGH_STATS.filter_map do |bucket, (stat, label, floor)|
      value = bucket_value(line, bucket, stat)
      next unless value && value >= floor

      best_before = earlier.map { |row| row_value(row, bucket) }.max.to_f
      label if value > best_before
    end
  end

  def bucket_value(line, bucket, stat)
    source = %i[tackles sacks].include?(bucket) ? line[:defense] : line[bucket]
    source && source[stat].to_f
  end

  def row_value(row, bucket)
    case bucket
    when :passing then row.passing_yards.to_f
    when :rushing then row.rushing_yards.to_f
    when :receiving then row.receiving_yards.to_f
    when :tackles then row.defense_tackles.to_f
    when :sacks then row.defense_sacks.to_f
    end
  end

  def int(value)
    value.to_i
  end
end
