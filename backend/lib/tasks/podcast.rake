namespace :podcast do
  desc "Write a two-host dialogue script from an exported weekly-review Markdown file into pod/scripts/: " \
       "rake podcast:script[../pod/markdown/2027_week-11-recap.md,2027,11,../pod/markdown/2027_week-12-preview.md]. " \
       "The optional 4th argument adds the next week's Big Game Breakdown preview as the second half of one combined " \
       "episode. MODEL=<id> overrides the model."
  task :script, %i[markdown_path year week_number preview_path] => :environment do |_task, args|
    path = File.expand_path(args.fetch(:markdown_path), Dir.pwd)
    abort "No such file: #{path}" unless File.exist?(path)
    preview_path = args[:preview_path].presence && File.expand_path(args[:preview_path], Dir.pwd)
    abort "No such file: #{preview_path}" if preview_path && !File.exist?(preview_path)

    turns = Podcast::ScriptWriter.new(
      markdown_path: path,
      preview_markdown_path: preview_path,
      year: args.fetch(:year),
      week_number: args.fetch(:week_number),
      model: ENV["MODEL"]
    ).call

    out_dir = Rails.root.join("..", "pod", "scripts").cleanpath
    FileUtils.mkdir_p(out_dir)
    base = preview_path ? "#{args.fetch(:year)}_week-#{args.fetch(:week_number)}-episode" : File.basename(path, ".md")
    out_path = out_dir.join("#{base}.txt")
    File.write(out_path, Podcast::ScriptWriter.to_text(turns))

    words = turns.sum { |turn| turn[:text].split.size }
    puts "Wrote #{out_path}"
    puts "#{turns.size} turns, #{words} words (~#{(words / 189.0).round} min at Gemini's ~189 wpm)"
    puts "Turns by speaker: #{turns.group_by { |turn| turn[:speaker] }.transform_values(&:size)}"
  end

  desc "Fact-check a script against its Markdown sources: rake podcast:fact_check[../pod/scripts/2027_week-11-episode.txt," \
       "../pod/markdown/2027_week-11-recap.md,../pod/markdown/2027_week-12-preview.md]. Writes <name>.factcheck.md " \
       "(the report) and <name>.checked.txt (the script with only the hard number/team/player/line fixes applied; " \
       "judgment calls are reported for you to decide) next to the script. MODEL=<id> overrides the model."
  task :fact_check, %i[script_path source_one source_two] => :environment do |_task, args|
    script_path = File.expand_path(args.fetch(:script_path), Dir.pwd)
    source_paths = [ args[:source_one], args[:source_two] ].compact_blank.map { |path| File.expand_path(path, Dir.pwd) }
    abort "Give at least one source Markdown file" if source_paths.empty?

    turns = File.readlines(script_path, chomp: true).filter_map do |line|
      match = /\A(ARLIS|TY):\s*(.+)\z/.match(line)
      { speaker: match[1], text: match[2] } if match
    end

    checker = Podcast::FactChecker.new(turns: turns, source_paths: source_paths, model: ENV["MODEL"])
    issues, corrected = checker.call

    base = script_path.delete_suffix(".txt")
    File.write("#{base}.factcheck.md", Podcast::FactChecker.report(issues, turns, checker.needs_review, checker.rejected))
    File.write("#{base}.checked.txt", Podcast::ScriptWriter.to_text(corrected))
    puts "#{issues.size} fixed automatically, #{checker.needs_review.size} need your call, " \
         "#{checker.rejected.size} flagged but rejected, out of #{turns.size} turns. Report: #{base}.factcheck.md"
    puts "Corrected script: #{base}.checked.txt"
    issues.each { |issue| puts "  fixed turn #{issue.turn} [#{issue.type}] #{issue.claim}" }
    checker.needs_review.each { |issue| puts "  REVIEW turn #{issue.turn} [#{issue.type}] #{issue.claim}" }
  end

  desc "Voice a whole script with Gemini and mix it with the intro/outro music into pod/voice_tests/<name>.mp3: " \
       "rake podcast:episode[../pod/scripts/2027_week-10-recap.txt]. Voiced chunks are cached, so a rerun resumes. REMIX=1 re-mixes the music only, from the saved speech file."
  task :episode, %i[script_path] => :environment do |_task, args|
    path = File.expand_path(args.fetch(:script_path), Dir.pwd)
    output = Podcast::EpisodeProducer.new(
      script_path: path,
      out_dir: Rails.root.join("..", "pod", "voice_tests").cleanpath.to_s,
      name: File.basename(path, ".txt")
    ).call(remix: ENV["REMIX"] == "1")
    puts "Wrote #{output}"
  end

  desc "Voice the first ~WORDS words (default 450, about 3 minutes) of a script with ElevenLabs and Gemini into " \
       "pod/voice_tests/: rake podcast:voice_test[../pod/scripts/2027_week-10-recap.txt]. ONLY=elevenlabs|gemini."
  task :voice_test, %i[script_path] => :environment do |_task, args|
    test = Podcast::VoiceTest.new(
      script_path: File.expand_path(args.fetch(:script_path), Dir.pwd),
      words: ENV.fetch("WORDS", 450).to_i,
      out_dir: Rails.root.join("..", "pod", "voice_tests").cleanpath.to_s
    )
    puts "Excerpt: #{test.turns.size} turns, #{test.turns.sum { |turn| turn[:text].size }} characters"

    %i[elevenlabs gemini].each do |provider|
      next if ENV["ONLY"] && ENV["ONLY"] != provider.to_s

      begin
        puts "#{provider}: #{test.public_send(provider)}"
      rescue StandardError => error
        puts "#{provider} FAILED: #{error.message}"
      end
    end
  end

  desc "Re-render an episode's cover art from its template (see Podcast::Cover) into pod/art/: " \
       "rake podcast:artwork[2028,week-16] (or win_totals, cfp-week-16, ...). SEASON_ID picks a season."
  task :artwork, %i[year slug] => :environment do |_task, args|
    season = ENV["SEASON_ID"].present? ? Season.find(ENV["SEASON_ID"]) : Season.where(year: args.fetch(:year)).order(:id).last
    spec = Podcast::EpisodeSpec.for(year: args.fetch(:year), slug: args.fetch(:slug), season: season) or abort("Unknown episode #{args[:slug].inspect}")
    Podcast::EpisodeRun.new(spec: spec, season_id: season&.id).regenerate_art
    puts "Wrote #{spec.art_path}"
  end

  desc "Download every episode's audio and art from the show's existing Spotify RSS feed (already saved at " \
       "pod/feed/backup/spotify_feed.xml) into pod/feed/backup/ and write imported.json. Resumable; changes nothing live."
  task backup_spotify: :environment do
    episodes = Podcast::SpotifyImporter.new.call
    bytes = episodes.sum { |episode| File.size(episode["audio_file"]) }
    puts "#{episodes.size} episodes backed up (#{(bytes / 1e9).round(2)} GB of audio) in pod/feed/backup/"
  end

  desc "Add the old Spotify-hosted episodes (from podcast:backup_spotify) to the new feed, with their original guids, " \
       "leaving out season 2 episodes 23 and 24, which the new combined episode replaces. DRY RUN unless CONFIRM=1."
  task backfill: :environment do
    live = ENV["CONFIRM"] == "1"
    result = Podcast::Publisher.new(live: live).backfill(exclude: [ [ 2, 23 ], [ 2, 24 ] ])
    puts live ? "LIVE. Feed address: #{result}" : "Dry run, nothing uploaded. Feed preview: #{result}"
  end

  desc "Rebuild feed.xml from the saved episode list and re-upload it. DRY RUN unless CONFIRM=1."
  task rebuild_feed: :environment do
    live = ENV["CONFIRM"] == "1"
    result = Podcast::Publisher.new(live: live).rebuild
    puts live ? "LIVE. Feed address: #{result}" : "Dry run, nothing uploaded. Feed preview: #{result}"
  end

  desc "Run an episode from the terminal (the Export page does the same): rake podcast:episode_run[2027,week-12] or " \
       "[2027,win_totals] (also roster_breakdown, midseason_report_cards, end_of_season_report_cards, portal_preview, " \
       "nsd_breakdown). Builds the source markdown from the app, writes and fact-checks the script, then PAUSES for " \
       "your review. Re-run with APPROVE=1 to voice, mix, write the description, make the cover and add the episode " \
       "to the feed (dry run unless CONFIRM=1). Steps already done are skipped. Optional: SEASON_ID, EPISODE (default: " \
       "next in the season), FORCE=1 (start over), MODEL."
  task :episode_run, %i[year slug] => :environment do |_task, args|
    season = ENV["SEASON_ID"].present? ? Season.find(ENV["SEASON_ID"]) : Season.where(year: args.fetch(:year)).order(:id).last
    spec = Podcast::EpisodeSpec.for(year: args.fetch(:year), slug: args.fetch(:slug), season: season) or abort("Unknown episode #{args[:slug].inspect}")
    Podcast::EpisodeRun.new(
      spec: spec, season_id: ENV["SEASON_ID"], episode: ENV["EPISODE"], live: ENV["CONFIRM"] == "1",
      force: ENV["FORCE"] == "1", model: ENV["MODEL"]
    ).call(approve: ENV["APPROVE"] == "1")
  end
end

namespace :podcast do
  desc "Upload a published episode to YouTube as its cover art over the audio: rake \"podcast:youtube[KEY]\" " \
       "(KEY as in pod/feed/episodes.json, e.g. rising-in-the-sun-belt-2029-week-0). Skips one already uploaded. " \
       "RENDER_ONLY=1 writes the video to tmp/ instead of uploading it."
  task :youtube, %i[key] => :environment do |_task, args|
    log = ->(message) { puts message }
    key = args.fetch(:key)
    if ENV["RENDER_ONLY"].present?
      entry = Podcast::Publisher.new.entry(key) or abort "No published episode #{key}"
      dir = Rails.root.join("tmp", "podcast_youtube", key).to_s
      FileUtils.mkdir_p(dir)
      puts "Wrote #{Podcast::YoutubeEpisode.new(key, log: log).render(entry, dir)}"
    else
      Podcast::YoutubeEpisode.new(key, log: log).call
    end
  end

  desc "Upload published episodes that aren't on YouTube yet, oldest first: rake podcast:youtube_backfill. " \
       "LIMIT=n (default 4) caps how many per run, since each upload costs 1600 of the 10,000 daily API quota " \
       "units shared with the game videos."
  task youtube_backfill: :environment do
    episodes = JSON.parse(File.read(Podcast::Publisher::MANIFEST))
    waiting = episodes.select { |entry| entry["youtube_id"].blank? }.sort_by { |entry| entry["published_at"] }
    puts "#{waiting.size} episode(s) not on YouTube yet"
    waiting.first(ENV.fetch("LIMIT", "4").to_i).each do |entry|
      Podcast::YoutubeEpisode.new(entry["key"], log: ->(message) { puts message }).call
    rescue Google::Apis::ClientError => e
      abort "Stopped at #{entry['key']}: #{e.message.lines.first&.strip} (quota runs out after about six uploads a day)"
    end
  end
end

namespace :podcast do
  # Not for the terminal (use podcast:episode_run): the Export page starts it, with the step's arguments in PODCAST_STEP.
  task run_step: :environment do
    Podcast::StepProcess.perform
  end
end
