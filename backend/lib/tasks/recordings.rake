namespace :recordings do
  desc "Free disk space once a new season starts: lists the stream recordings (streams/<channel>/<start>.ts) of earlier " \
       "seasons whose full game is on YouTube, and DELETE=1 deletes them. Only the video goes: the tape, play log, " \
       "scouting report and other small files stay, so scoring summaries and drive charts can still be rebuilt " \
       "(rebuilding highlights would need the video again, from YouTube or Twitch). Recordings attached to no game " \
       "(practice games, duplicates) that started before the current season's first attached recording are listed " \
       "too and deleted only with UNATTACHED=1. A recording any current-season game uses is never touched."
  task cleanup: :environment do
    streams = GameScoring::Recordings::STREAMS_DIR
    started_at = lambda do |id|
      Time.zone.parse(id.split("/").last[0, 19].sub(/\A(\d{4}-\d\d-\d\d)_(\d\d)-(\d\d)-(\d\d)\z/, '\1 \2:\3:\4'))
    rescue ArgumentError
      nil
    end
    gigabytes = ->(paths) { (paths.sum { |path| File.size(path) } / 1e9).round(1) }

    current_year = Dynasty.all.to_h { |dynasty| [ dynasty.id, dynasty.seasons.maximum(:year) ] }
    games = Game.where.not(scoring_summary: nil).includes(:game_videos, :home_college, :away_college, week: :season).to_a
    in_use, old_games = games.partition { |game| game.week.season.year == current_year[game.week.season.dynasty_id] }
    keep = in_use.to_set { |game| game.scoring_summary["source"] }
    season_start = in_use.filter_map { |game| started_at.call(game.scoring_summary["source"]) }.min

    deletable, waiting = [], []
    old_games.sort_by { |game| [ game.week.season.year, game.week.number ] }.each do |game|
      source = game.scoring_summary["source"]
      path = streams.join("#{source}.ts")
      next if keep.include?(source) || !path.file?

      label = "#{source}.ts  #{game.week.season.year} wk #{game.week.number} #{game.away_college.name} at #{game.home_college.name}"
      (game.game_videos.any? { |video| video.kind == "full" } ? deletable : waiting) << [ path.to_s, label ]
    end

    attached = games.to_set { |game| game.scoring_summary["source"] }
    unattached = Dir[streams.join("*", "*.ts")].sort.filter_map do |path|
      id = "#{File.basename(File.dirname(path))}/#{File.basename(path, '.ts')}"
      start = started_at.call(id)
      next if attached.include?(id) || start.nil? || season_start.nil? || start >= season_start

      [ path, "#{id}.ts  not attached to a game" ]
    end
    unattached.uniq!(&:first)
    deletable.uniq!(&:first)

    puts "Current season(s): #{current_year.values.compact.uniq.join(', ')}. First recording this season: #{season_start || 'none'}."
    puts "\nEarlier seasons, full game on YouTube (#{deletable.size}, #{gigabytes.call(deletable.map(&:first))} GB):"
    deletable.each { |_path, label| puts "  #{label}" }
    puts "\nEarlier seasons, no full game on YouTube yet, kept (#{waiting.size}):" if waiting.any?
    waiting.each { |_path, label| puts "  #{label}" }
    puts "\nAttached to no game, from before this season (#{unattached.size}, #{gigabytes.call(unattached.map(&:first))} GB):"
    unattached.each { |_path, label| puts "  #{label}" }

    targets = deletable.map(&:first)
    targets += unattached.map(&:first) if ENV["UNATTACHED"].present?
    if ENV["DELETE"].blank?
      puts "\nDry run. DELETE=1 deletes the first list#{' and UNATTACHED=1 the last' if unattached.any?} (#{gigabytes.call(targets)} GB as asked now)."
      next
    end

    freed = gigabytes.call(targets)
    targets.each { |path| File.delete(path) }
    puts "\nDeleted #{targets.size} recordings, #{freed} GB."
  end
end
