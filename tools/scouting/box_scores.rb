# Dumps the box scores of every game that has a recording attached, as the answer key for tools/scouting/regress.py.
#
#   cd backend && bin/rails runner ../tools/scouting/box_scores.rb   (writes streams/.box_scores.json)
#
# One entry per game: its recording (by its tape, which outlives the video), which scoreboard side is the home team, and both teams' box score
# lines (left first, as the scoreboard shows them).
FIELDS = %w[final_score total_plays rushes passing_attempts first_downs total_offense third_down_attempts third_down_conversions
            fourth_down_attempts fourth_down_conversions punts turnovers fumbles_lost interceptions_thrown penalties
            two_point_attempts rushing_tds passing_tds points_in_quarter_1 points_in_quarter_2 points_in_quarter_3 points_in_quarter_4].freeze

games = Game.where.not(scoring_summary: nil).includes(:college_game_stats, :home_college, :away_college).filter_map do |game|
  source = game.scoring_summary["source"]
  next unless source && File.exist?(GameScoring::Recordings::STREAMS_DIR.join("#{source}.tape.json.gz"))

  stats = game.college_game_stats.index_by(&:college_id)
  home, away = stats.values_at(game.home_college_id, game.away_college_id)
  next unless home&.final_score && away&.final_score

  report_path = GameScoring::Recordings::STREAMS_DIR.join("#{source}.scout.json")
  home_is_left = report_path.exist? ? GameScoring::Recordings.new(game).send(:orientation, JSON.parse(report_path.read)) : nil
  next if home_is_left.nil?

  line = ->(college, stat) { { "team" => college.name }.merge(stat.attributes.slice(*FIELDS)) }
  sides = [ line.(game.home_college, home), line.(game.away_college, away) ]
  { "game_id" => game.id, "recording" => source, "home_is_left" => home_is_left, "sides" => home_is_left ? sides : sides.reverse }
end

File.write(GameScoring::Recordings::STREAMS_DIR.join(".box_scores.json"), JSON.pretty_generate(games.sort_by { |g| g["game_id"] }))
puts "#{games.size} games"
