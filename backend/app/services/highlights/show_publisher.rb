require "google/apis/youtube_v3"

module Highlights
  # Makes a game's Highlights Show (Highlights::Classic) and swaps it in for the quick cut: uploads it public into the
  # year's Highlights playlist as "<matchup> - <year> Week N Highlights Show", points the game's highlights GameVideo at
  # it, edits the Discord post, then deletes the quick cut from YouTube (it offers nothing once the show is up).
  #
  # Started in the background by Youtube::Uploader right after a quick cut is uploaded (rake highlights:show[GAME_ID]);
  # one show is made at a time (voicing uses the GPU), the rest wait their turn.
  class ShowPublisher
    LOCK = Rails.root.join("tmp", "highlights_show.lock")
    LOG = Rails.root.join("log", "highlights_show.log")

    # A show can be made from a game whose scoring summary came from a play-by-play log.
    def self.possible?(game)
      source = game.scoring_summary&.dig("source")
      source.present? && GameScoring::PlayLog.path(source).exist?
    end

    def self.quick_cut?(video) = video.kind == "highlights" && video.title.to_s.include?("Quick Cut")

    def self.show?(video) = video.kind == "highlights" && video.title.to_s.end_with?("Highlights Show")

    # Runs rake highlights:show for the game in a detached process, logging to log/highlights_show.log.
    def self.start(game)
      log = File.open(LOG, "a")
      pid = Process.spawn({ "RAILS_ENV" => Rails.env }, Rails.root.join("bin", "rails").to_s, "highlights:show[#{game.id}]",
                          chdir: Rails.root.to_s, out: log, err: log, pgroup: true)
      Process.detach(pid)
      pid
    end

    # Every quick cut still waiting for its show (after a failed or interrupted run): start them again. Each waits its
    # turn, and one whose show is already up just exits.
    def self.catch_up
      GameVideo.where(kind: "highlights", provider: "youtube").where("title LIKE ?", "%Quick Cut%").includes(:game).find_each do |video|
        start(video.game)
      end
    end

    def self.title(game)
      week = game.week
      "#{game.away_college.name} at #{game.home_college.name} - #{week.season.year} #{week.name || "Week #{week.number}"} Highlights Show"
    end

    def initialize(game)
      @game = game
    end

    def call
      File.open(LOCK, File::CREAT | File::RDWR) do |lock|
        lock.flock(File::LOCK_EX) # wait for any other show to finish
        @game.reload
        quick_cut = @game.game_videos.find { |video| video.kind == "highlights" && video.provider == "youtube" }
        return log("game #{@game.id} has no highlights video") unless quick_cut
        return log("game #{@game.id} already has its Highlights Show (#{quick_cut.source})") if self.class.show?(quick_cut)
        return log("game #{@game.id}'s highlights aren't a quick cut; left alone") unless self.class.quick_cut?(quick_cut)

        path = Classic.new(@game).call
        id = upload(path)
        old = quick_cut.source
        quick_cut.update!(source: id, title: self.class.title(@game))
        announce
        delete(old)
        log("game #{@game.id}: Highlights Show https://youtu.be/#{id} replaced the quick cut #{old}")
        id
      end
    end

    private

    def upload(path)
      video = Google::Apis::YoutubeV3::Video.new(
        snippet: Google::Apis::YoutubeV3::VideoSnippet.new(title: self.class.title(@game), description: description, category_id: "20"),
        status: Google::Apis::YoutubeV3::VideoStatus.new(privacy_status: "public", self_declared_made_for_kids: false)
      )
      # a corrected show replacing one already up doesn't ping subscribers again (YouTube can't swap a video's file)
      current = @game.game_videos.find { |v| v.kind == "highlights" && v.provider == "youtube" }
      notify = !(current && self.class.show?(current))
      id = youtube.insert_video("snippet,status", video, upload_source: path.to_s, content_type: "video/*", notify_subscribers: notify).id
      begin
        Classic.new(@game).set_thumbnail(id)
      rescue Google::Apis::ClientError => e
        log("thumbnail for #{id} failed: #{e.message}")
      end
      begin
        Youtube::Playlists.new(youtube).add(id, year: @game.week.season.year, kind: "highlights")
      rescue Google::Apis::Error => e
        log("playlist for #{id} failed: #{e.message} (rake youtube:playlists sorts it)")
      end
      id
    end

    def description
      "#{@game.away_college.name} at #{@game.home_college.name}, #{@game.week.season.year} dynasty season: the highlights " \
        "as a studio highlight show."
    end

    def announce
      @game.game_videos.reset
      Discord::GameVideoPost.new(@game).call
    rescue StandardError => e
      log("Discord edit for game #{@game.id} failed: #{e.message}")
    end

    def delete(video_id)
      youtube.delete_video(video_id)
    rescue Google::Apis::Error => e
      log("couldn't delete the quick cut #{video_id}: #{e.message}")
    end

    def youtube
      @youtube ||= Google::Apis::YoutubeV3::YouTubeService.new.tap { |service| service.authorization = Youtube::Credentials.authorized_client }
    end

    def log(message)
      line = "[#{Time.current.strftime('%Y-%m-%d %H:%M')}] #{message}"
      puts line
      line
    end
  end
end
