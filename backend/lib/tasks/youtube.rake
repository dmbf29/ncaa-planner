require "socket"
require "securerandom"
require "uri"

namespace :youtube do
  desc "Make every game video on YouTube public (they used to be uploaded unlisted). Skips ones already public, so " \
       "it's safe to re-run. DRY_RUN=1 lists only. Each change costs 50 of the 10,000 daily quota units."
  task make_public: :environment do
    require "google/apis/youtube_v3"
    service = Google::Apis::YoutubeV3::YouTubeService.new
    service.authorization = Youtube::Credentials.authorized_client
    titles = GameVideo.where(provider: "youtube").pluck(:source, :title).to_h
    found = titles.keys.each_slice(50).flat_map { |ids| service.list_videos("status", id: ids.join(",")).items || [] }
    (titles.keys - found.map(&:id)).each { |id| puts "MISSING #{id} #{titles[id]}: not on YouTube any more" }

    found.each do |video|
      if video.status.privacy_status == "public"
        puts "OK      #{video.id} #{titles[video.id]}"
        next
      end
      puts "#{ENV["DRY_RUN"].present? ? "WOULD   " : "PUBLIC  "}#{video.id} #{titles[video.id]} (was #{video.status.privacy_status})"
      next if ENV["DRY_RUN"].present?

      # The fetched status is sent back with only the privacy changed: an update replaces the whole part.
      video.status.privacy_status = "public"
      service.update_video("status", Google::Apis::YoutubeV3::Video.new(id: video.id, status: video.status))
    rescue Google::Apis::ClientError => e
      abort "Stopped at #{video.id}: #{e.message.lines.first&.strip} (re-run tomorrow if the daily quota ran out)"
    end
  end

  desc "Put every uploaded game video and podcast episode in its yearly playlist (\"2029 Full Games\", \"2029 Highlights\", " \
       "\"2029 Podcasts\"), making playlists as needed. Skips videos already in theirs, so it's safe to re-run. DRY_RUN=1 lists only. " \
       "Each add costs 50 of the 10,000 daily quota units."
  task playlists: :environment do
    require "google/apis/youtube_v3"
    videos = GameVideo.where(provider: "youtube").includes(game: { week: :season }).to_a
                      .sort_by { |video| [ video.game.week.season.year, video.game.week.number, video.game_id, video.kind ] }
                      .map { |video| [ video.source, video.game.week.season.year, video.kind, video.title ] }
    episodes = JSON.parse(File.read(Podcast::Publisher::MANIFEST)).select { |entry| entry["youtube_id"].present? }
                   .sort_by { |entry| entry["published_at"] }
                   .map { |entry| [ entry["youtube_id"], Podcast::Show.year_for(entry["season"]), "podcast", entry["title"] ] }

    if ENV["DRY_RUN"].present?
      (videos + episodes).each { |id, year, kind, title| puts "#{Youtube::Playlists.title_for(year, kind).ljust(18)} #{id} #{title}" }
      next
    end

    service = Google::Apis::YoutubeV3::YouTubeService.new
    service.authorization = Youtube::Credentials.authorized_client
    playlists = Youtube::Playlists.new(service)
    (videos + episodes).each do |id, year, kind, title|
      playlists.add(id, year: year, kind: kind)
      puts "#{Youtube::Playlists.title_for(year, kind).ljust(18)} #{id} #{title}"
    rescue Google::Apis::ClientError => e
      abort "Stopped at #{id}: #{e.message.lines.first&.strip} (re-run tomorrow if the daily quota ran out)"
    end
  end

  desc "One-time sign-in: opens Google's consent page, catches the redirect on a local port, checks the " \
       "Rising from the Sun Belt channel was picked, and saves YOUTUBE_REFRESH_TOKEN in backend/.env. Needs YOUTUBE_CLIENT_ID and YOUTUBE_CLIENT_SECRET."
  task authorize: :environment do
    server = TCPServer.new("127.0.0.1", 0)
    redirect_uri = "http://127.0.0.1:#{server.addr[1]}"
    state = SecureRandom.hex(16)

    client = Youtube::Credentials.client(redirect_uri: redirect_uri)
    url = client.authorization_uri(
      state: state, access_type: "offline", prompt: "consent", include_granted_scopes: "false"
    ).to_s

    puts "Opening Google's sign-in page. If it doesn't open, paste this URL into your browser:\n\n#{url}\n\n"
    system("open", url) if RUBY_PLATFORM.include?("darwin")

    socket = server.accept
    request_line = socket.gets.to_s
    params = URI.decode_www_form(URI.parse(request_line.split[1].to_s).query.to_s).to_h
    ok = params["state"] == state && params["code"].present?
    socket.print "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\n" \
                 "#{ok ? "Done. You can close this tab and return to the terminal." : "Sign-in failed: #{params["error"] || "state mismatch"}"}"
    socket.close
    server.close
    abort "Sign-in failed: #{params["error"] || "state mismatch"}" unless ok

    client.code = params["code"]
    client.fetch_access_token!
    abort "Google returned no refresh token. Remove the app at myaccount.google.com/permissions and run this again." if client.refresh_token.blank?

    require "google/apis/youtube_v3"
    service = Google::Apis::YoutubeV3::YouTubeService.new
    service.authorization = client
    channel = service.list_channels("snippet", mine: true).items&.first
    unless channel&.id == Youtube::Credentials::CHANNEL_ID
      abort "That signed in to #{channel ? "\"#{channel.snippet.title}\"" : "an account with no channel"}, not Rising from the Sun Belt. " \
            "Nothing was saved. Run this again and pick the other account in Google's list."
    end

    Youtube::Credentials.save_refresh_token(client.refresh_token)
    puts "Signed in to \"#{channel.snippet.title}\" and saved the new token in backend/.env. No restart needed."
    puts "Upload anything that was waiting with: bin/rails youtube:publish_pending"
  end

  desc "Upload a video file for a game as public: rake youtube:upload[GAME_ID,/path/to/game.mp4,Optional title]. TWITCH_VOD=<id> is optional."
  task :upload, %i[game_id path title] => :environment do |_task, args|
    game = Game.find(args.fetch(:game_id))
    video = Youtube::Uploader.new(game, File.expand_path(args.fetch(:path)), title: args[:title], twitch_vod_id: ENV["TWITCH_VOD"]).call
    puts "Uploaded https://youtu.be/#{video.source} and attached it to game #{game.id}"
  end

  desc "Give every uploaded video a title ending in \"Highlights\" or \"Full Game\" (on YouTube and in game_videos). " \
       "Keeps each video's description and category (YouTube's update replaces the whole snippet). DRY_RUN=1 only lists; " \
       "ONLY=<video id> does one video."
  task retitle: :environment do
    service = Google::Apis::YoutubeV3::YouTubeService.new
    service.authorization = Youtube::Credentials.authorized_client
    suffixes = { "highlights" => "Highlights", "full" => "Full Game" }

    videos = GameVideo.where(provider: "youtube").includes(game: [ :home_college, :away_college, { week: :season } ]).to_a
    videos = videos.select { |video| video.source == ENV["ONLY"] } if ENV["ONLY"].present?
    videos.each_slice(50) do |batch|
      remote = service.list_videos("snippet", id: batch.map(&:source).join(",")).items.index_by(&:id)
      batch.each do |video|
        snippet = remote[video.source]&.snippet
        unless snippet
          puts "MISSING #{video.source} (game #{video.game_id}): not on YouTube any more"
          next
        end
        suffix = suffixes.fetch(video.kind)
        kept = snippet.title[/\s(Highlights \(Quick Cut\)|Highlights Show)\z/, 1] if video.kind == "highlights"
        base = snippet.title.sub(/\s+(Highlights \(Quick Cut\)|Highlights Show|Highlights|Full Game)\z/, "")
        title = "#{base} #{kept || suffix}"
        if snippet.title == title && video.title == title
          puts "OK      #{video.source} #{title}"
          next
        end
        puts "#{ENV["DRY_RUN"].present? ? "WOULD   " : "RENAME  "}#{video.source} #{snippet.title.inspect} -> #{title.inspect}"
        next if ENV["DRY_RUN"].present?

        snippet.title = title
        service.update_video("snippet", Google::Apis::YoutubeV3::Video.new(id: video.source, snippet: snippet))
        video.update!(title: title)
      rescue Google::Apis::ClientError, Google::Apis::AuthorizationError => e
        abort "Stopped at #{video.source}: #{e.message.lines.first&.strip}"
      end
    end
  end

  desc "Build and upload everything still missing: the highlights of every game with a scoring summary first, then the full " \
       "games. Safe to start twice (a lock lets only one run go; it picks up games attached meanwhile) and to re-run after " \
       "YouTube's daily upload limit stops it. Attaching a scoring summary starts this in the background. " \
       "PRIORITY_GAME=<id> does that game first."
  task publish_pending: :environment do
    lock = File.open(Rails.root.join("tmp", "youtube_publish.lock"), File::CREAT | File::RDWR)
    unless lock.flock(File::LOCK_EX | File::LOCK_NB)
      puts "Another publish run is active; it will pick up this game too."
      next
    end

    ENV["UPLOAD"] = "1"
    publish = lambda do
      %w[highlights:build_scored youtube:upload_scored].each do |name|
        task = Rake::Task[name]
        task.reenable
        task.invoke
      end
    end
    # The game that was just attached goes first (highlights, then the full game), ahead of the older backlog.
    if ENV["PRIORITY_GAME"].present?
      ENV["ONLY"] = ENV["PRIORITY_GAME"]
      publish.call
      ENV.delete("ONLY")
    end
    publish.call
    Highlights::ShowPublisher.catch_up
  end

  desc "Upload the stream recording behind every game's scoring summary that has no video yet, oldest week first. " \
       "The game's menus (play call, stats, pause) are cut out by tools/scouting/cut_menus.py (a re-encode, a few " \
       "minutes a game), up to the game's Final card when tools/scouting/game_edges.py found it; MENUS=1 keeps them " \
       "(a plain .ts to .mp4 remux). Re-run it to resume: it stops cleanly " \
       "when YouTube's daily upload quota runs out (about 6 videos on the default quota). DRY_RUN=1 only lists; LIMIT=<n> caps the count."
  task upload_scored: :environment do
    streams = Rails.root.join("..", "streams").expand_path
    cut_menus = Rails.root.join("..", "tools", "scouting", "cut_menus.py").expand_path
    recording_length = ->(path) { `ffprobe -v error -show_entries format=duration -of csv=p=0 #{path.to_s.shellescape}`.to_f }
    games = Game.where.not(scoring_summary: nil).includes(:home_college, :away_college, :game_videos, week: :season)
                .reject { |game| game.game_videos.any? { |video| video.kind == "full" } }
                .sort_by { |game| [ game.week.season.year, game.week.number, game.id ] }
    games = games.select { |game| game.id == ENV["ONLY"].to_i } if ENV["ONLY"].present?
    games = games.first(ENV["LIMIT"].to_i) if ENV["LIMIT"].present?

    games.each do |game|
      source = streams.join("#{game.scoring_summary["source"]}.ts")
      label = "#{game.id} #{game.away_college.name} at #{game.home_college.name} (#{game.week.season.year} wk #{game.week.number})"
      unless source.file?
        puts "SKIP #{label}: no recording at #{source}"
        next
      end
      if ENV["DRY_RUN"].present?
        puts "WOULD UPLOAD #{label}: #{source.basename} #{(source.size / 1e9).round(2)} GB"
        next
      end

      Dir.mktmpdir("youtube-upload") do |dir|
        mp4 = File.join(dir, "game.mp4")
        # Stop at the end of the game (the "Final" card) so the post-game menus and their music stay out of the video.
        final_end = GameScoring::Edges.new(game.scoring_summary["source"]).final_end
        cut = ENV["MENUS"].blank? && File.executable?(RosterVideoJob::PYTHON) &&
              system(RosterVideoJob::PYTHON, cut_menus.to_s, source.to_s, (final_end || recording_length.call(source)).to_s, mp4)
        unless cut
          puts "Uploading #{label} with its menus: cut_menus.py didn't run" if ENV["MENUS"].blank?
          trim = final_end ? [ "-to", final_end.to_s ] : []
          remux = ->(*codecs) { system("ffmpeg", "-v", "error", "-y", "-i", source.to_s, *trim, *codecs, "-movflags", "+faststart", mp4) }
          # A corrupt audio packet in the recording fails the plain copy; re-encoding only the audio gets past it.
          remux.call("-c", "copy") || remux.call("-c:v", "copy", "-c:a", "aac", "-b:a", "160k") || abort("ffmpeg failed on #{label}")
        end
        video = Youtube::Uploader.new(game, mp4).call
        puts "UPLOADED #{label}: https://youtu.be/#{video.source}"
      end
    rescue Google::Apis::ClientError, Google::Apis::RateLimitError => e
      abort "Stopped at #{label}: #{e.message.lines.first&.strip}. Run again after the quota resets (midnight Pacific)." if e.message.match?(/quota|uploadLimitExceeded/i)
      raise
    end
  end
end

namespace :highlights do
  desc "Cut a highlights video from a game's recording into streams/highlights/game-<id>.mp4: rake highlights:build[GAME_ID]. " \
       "A summary attached from a play-by-play log (GameScoring::PlayLog) gives one clip per play, snap to whistle: every score, " \
       "turnover, 4th-down conversion or stop and big gain. Older summaries: every scoring play (~18s before to ~6s after) plus " \
       "any turnovers found by tools/scouting/key_plays.py; LEAD=<seconds> and TAIL=<seconds> change the padding around their " \
       "scoring plays and TURNOVERS=0 leaves turnovers out. UPLOAD=1 also uploads it to YouTube as the game's highlights."
  task :build, %i[game_id] => :environment do |_task, args|
    game = Game.includes(:home_college, :away_college, week: :season).find(args.fetch(:game_id))
    output = Highlights::Builder::OUTPUT_DIR.join("game-#{game.id}.mp4")
    builder = Highlights::Builder.new(game, lead: (ENV["LEAD"] || Highlights::Builder::SCORE_PADDING[:lead]).to_f,
                                        tail: (ENV["TAIL"] || Highlights::Builder::SCORE_PADDING[:tail]).to_f, turnovers: ENV["TURNOVERS"] != "0")
    moments = builder.call(output)
    puts "Wrote #{output} (#{(output.size / 1e6).round} MB)"

    if ENV["UPLOAD"].present?
      abort "Game #{game.id} already has a highlights video." if game.game_videos.exists?(kind: "highlights")

      description = Highlights::Builder.description(game, moments)
      video = Youtube::Uploader.new(game, output.to_s, kind: "highlights", description: description).call
      puts "Uploaded https://youtu.be/#{video.source} as the highlights for game #{game.id}"
    end
  end

  desc "Build highlights for every game with a scoring summary and a recording, oldest week first, skipping games whose " \
       "file already exists (FORCE=1 rebuilds). UPLOAD=1 also uploads each one that has no highlights video yet, and stops " \
       "cleanly when YouTube's upload limit is hit (re-run it the next day)."
  task build_scored: :environment do
    games = Game.where.not(scoring_summary: nil).includes(:home_college, :away_college, :game_videos, week: :season)
                .sort_by { |game| [ game.week.season.year, game.week.number, game.id ] }
    games = games.select { |game| game.id == ENV["ONLY"].to_i } if ENV["ONLY"].present?

    games.each do |game|
      label = "#{game.id} #{game.away_college.name} at #{game.home_college.name} (#{game.week.season.year} wk #{game.week.number})"
      output = Highlights::Builder::OUTPUT_DIR.join("game-#{game.id}.mp4")
      moments = nil
      if output.exist? && ENV["FORCE"].blank?
        puts "HAVE #{label}"
      else
        begin
          moments = Highlights::Builder.new(game).call(output)
          puts "BUILT #{label}: #{moments.size} moments, #{(output.size / 1e6).round} MB"
        rescue Highlights::Builder::Error => e
          puts "SKIP #{label}: #{e.message}"
          next
        end
      end
      next if ENV["UPLOAD"].blank? || game.game_videos.any? { |video| video.kind == "highlights" }

      moments ||= Highlights::Builder.new(game).moments_for_description
      description = Highlights::Builder.description(game, moments)
      begin
        video = Youtube::Uploader.new(game, output.to_s, kind: "highlights", description: description).call
        puts "UPLOADED #{label}: https://youtu.be/#{video.source}"
      rescue Google::Apis::ClientError, Google::Apis::RateLimitError => e
        abort "Stopped at #{label}: #{e.message.lines.first&.strip}. Run again after the limit resets." if e.message.match?(/quota|uploadLimitExceeded/i)
        raise
      end
    end
  end
end
