require "open3"
require "google/apis/youtube_v3"

module Podcast
  # Puts a published podcast episode on YouTube: the episode's cover art as a still picture over its audio. Works from
  # the episode's entry in pod/feed/episodes.json (title, description, Cloudinary audio and art), so any published
  # episode can be uploaded, old ones included; the YouTube id is saved back on that entry so it is never uploaded twice.
  #
  # Each upload costs 1600 of the API project's 10,000 daily quota units (shared with the game videos), so about six
  # uploads a day is the most there is.
  class YoutubeEpisode
    WIDTH = 1920
    HEIGHT = 1080
    ART_SIZE = 960
    PRIVACY = "public"
    SPORTS_CATEGORY = "17".freeze
    TITLE_LIMIT = 100

    def self.configured?
      %w[YOUTUBE_CLIENT_ID YOUTUBE_CLIENT_SECRET YOUTUBE_REFRESH_TOKEN].all? { |name| ENV[name].present? }
    end

    def initialize(key, log: ->(message) { Rails.logger.info("[podcast youtube] #{message}") })
      @key = key
      @log = log
    end

    # Renders and uploads unless already uploaded. Returns the YouTube video id.
    def call
      entry = Publisher.new.entry(@key) or raise ArgumentError, "No published episode #{@key}"
      return entry["youtube_id"] if entry["youtube_id"].present?

      Dir.mktmpdir("podcast-youtube") do |dir|
        video = render(entry, dir)
        id = upload(entry, video)
        Publisher.new.record_youtube_id(@key, id)
        @log.call("uploaded #{entry['title']} -> https://youtu.be/#{id}")
        link_on_discord
        id
      end
    end

    # The finished video file, written to `dir`. Public so a render can be checked without uploading.
    def render(entry, dir)
      frame = File.join(dir, "frame.png")
      video = File.join(dir, "episode.mp4")
      art = entry["art_url"].presence || Show::COVER_SOURCE

      @log.call("rendering the frame for #{entry['title']}")
      # The art, blurred and darkened to fill the 16:9 frame, with the art itself sharp in the middle.
      ffmpeg("-i", art, "-filter_complex",
             "[0:v]scale=#{WIDTH}:#{WIDTH},crop=#{WIDTH}:#{HEIGHT},boxblur=40:2,eq=brightness=-0.25[bg];" \
             "[0:v]scale=#{ART_SIZE}:#{ART_SIZE}:flags=lanczos[fg];" \
             "[bg][fg]overlay=(W-w)/2:(H-h)/2",
             "-frames:v", "1", frame)

      @log.call("encoding the video (#{(entry['duration'].to_i / 60.0).round} min of audio)")
      # One frame a second is plenty for a still picture and keeps the encode to a minute or two.
      audio = local_or_url(entry)
      ffmpeg("-loop", "1", "-framerate", "1", "-i", frame, "-i", audio, "-t", audio_seconds(audio).to_s,
             "-c:v", "libx264", "-preset", "veryfast", "-tune", "stillimage", "-pix_fmt", "yuv420p", "-r", "1", "-g", "10",
             "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", video)
      video
    end

    private

    # Adds the YouTube link to the episode's Discord announcement. A Discord or Spotify problem never fails the upload.
    def link_on_discord
      @log.call("linked it on Discord") if Discord::PodcastEpisodePost.refresh(@key)
    rescue StandardError => e
      @log.call("couldn't add the YouTube link on Discord: #{e.message}")
    end

    def upload(entry, path)
      @log.call("uploading to YouTube (#{PRIVACY})")
      service = Google::Apis::YoutubeV3::YouTubeService.new
      service.authorization = Youtube::Credentials.authorized_client
      service.client_options.send_timeout_sec = 3600
      video = Google::Apis::YoutubeV3::Video.new(
        snippet: Google::Apis::YoutubeV3::VideoSnippet.new(title: title(entry), description: description(entry), category_id: SPORTS_CATEGORY),
        status: Google::Apis::YoutubeV3::VideoStatus.new(privacy_status: PRIVACY, self_declared_made_for_kids: false)
      )
      uploaded = service.insert_video("snippet,status", video, upload_source: path, content_type: "video/mp4")
      add_to_playlist(service, uploaded.id, entry)
      uploaded.id
    end

    # Adds the video to its year's "Podcasts" playlist. A playlist problem never fails the upload, since the video is
    # already up; `rake youtube:playlists` sorts anything missed.
    def add_to_playlist(service, video_id, entry)
      Youtube::Playlists.new(service).add(video_id, year: Show.year_for(entry["season"]), kind: "podcast")
    rescue Google::Apis::Error => e
      @log.call("couldn't add #{video_id} to its playlist: #{e.message}")
    end

    # The episode's own mp3 if it's still on this Mac (a faster read), otherwise its Cloudinary copy.
    def local_or_url(entry)
      local = Dir.glob(File.join(Show::ROOT, "podcast_audio", "*.mp3")).find { |file| File.size(file) == entry["audio_bytes"] }
      local || entry.fetch("audio_url")
    end

    # Exact audio length: -shortest overshoots by up to a minute with a looped picture, leaving silence at the end.
    def audio_seconds(audio)
      out, = Open3.capture2("ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", audio)
      Float(out.strip)
    end

    def title(entry)
      full = "#{entry['title']} | #{Show::TITLE}"
      clean(full.length <= TITLE_LIMIT ? full : entry["title"].truncate(TITLE_LIMIT))
    end

    def description(entry)
      clean(<<~TEXT.strip.truncate(5000))
        #{entry['description']}

        #{Show::TITLE}, season #{entry['season']} episode #{entry['episode']}.
        Also on Spotify: https://open.spotify.com/show/#{Spotify::Episodes::SHOW_ID}
      TEXT
    end

    # YouTube refuses titles and descriptions containing angle brackets.
    def clean(text) = text.tr("<>", "‹›")

    def ffmpeg(*args)
      _out, err, status = Open3.capture3("ffmpeg", "-loglevel", "error", "-y", *args)
      raise "ffmpeg failed: #{err}" unless status.success?
    end
  end
end
