require "google/apis/youtube_v3"

module Youtube
  # Uploads a video file to the channel as public and records it on the game as a GameVideo.
  # Note: until the API project passes YouTube's compliance audit, YouTube forces API uploads
  # to private; the video id is still saved and the video can be made public in YouTube Studio.
  class Uploader
    def initialize(game, path, title: nil, twitch_vod_id: nil, kind: "full", description: nil)
      @game = game
      @path = path
      @kind = kind # default_title reads it
      @title = title.presence || default_title
      @twitch_vod_id = twitch_vod_id
      @description = description
    end

    def call
      raise ArgumentError, "No such file: #{@path}" unless File.file?(@path)

      service = Google::Apis::YoutubeV3::YouTubeService.new
      service.authorization = Credentials.authorized_client
      video = Google::Apis::YoutubeV3::Video.new(
        snippet: Google::Apis::YoutubeV3::VideoSnippet.new(title: @title, description: description, category_id: "20"),
        status: Google::Apis::YoutubeV3::VideoStatus.new(privacy_status: "public", self_declared_made_for_kids: false)
      )
      uploaded = service.insert_video("snippet,status", video, upload_source: @path, content_type: "video/*")

      video = @game.game_videos.create!(provider: "youtube", source: uploaded.id, title: @title, kind: @kind, source_twitch_vod_id: @twitch_vod_id)
      add_to_playlist(service, uploaded.id)
      announce
      video
    end

    private

    # Posts to Discord once the game has both its highlights and full video. A Discord problem never fails the upload.
    def announce
      @game.game_videos.reset
      Discord::GameVideoPost.new(@game).call
    rescue StandardError => e
      Rails.logger.warn("Discord post for game #{@game.id} failed: #{e.message}")
    end

    # Adds the video to its year's "Full Games" or "Highlights" playlist. Never fails the upload; `rake youtube:playlists`
    # sorts anything missed.
    def add_to_playlist(service, video_id)
      Playlists.new(service).add(video_id, year: @game.week.season.year, kind: @kind)
    rescue Google::Apis::Error => e
      Rails.logger.warn("Playlist for YouTube video #{video_id} failed: #{e.message}")
    end

    def default_title
      week = @game.week
      "#{@game.away_college.name} at #{@game.home_college.name} - #{week.season.year} #{week.name || "Week #{week.number}"} #{@kind == "highlights" ? "Highlights" : "Full Game"}"
    end

    def description
      return @description if @description

      "#{@game.away_college.name} at #{@game.home_college.name}, #{@game.week.season.year} dynasty season."
    end
  end
end
