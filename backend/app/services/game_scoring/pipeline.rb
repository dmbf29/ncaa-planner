module GameScoring
  # Local-only: where one game's stream recording is on its way to YouTube, for the status card on the game page.
  # Every step is read off what the tools leave behind; nothing here starts or changes anything:
  #
  #   recording   streams/<channel>/<start>.ts, still growing while the stream is live (twitch-recorder.sh),
  #               or <start>.ts.part while the saved broadcast downloads (twitch_vods.py, every 10 minutes or StreamCheck)
  #   scoreboard  <start>.scout.json + .plays.json + .keyplays.json + .edges.json (tools/scouting/scout_watch.py, started
  #               by twitch_vods.py when a download finishes, else every 5 minutes; the last two are written last)
  #   attach      games.scoring_summary (the game page or the dashboard's recording inbox)
  #   highlights  streams/highlights/game-<id>.mp4, then a "highlights" GameVideo (rake youtube:publish_pending)
  #   full game   a "full" GameVideo (same run)
  #
  # Before a recording is attached, the game's recordings are found by its coaches' Twitch channels (coaches.twitch_name),
  # falling back to the channels the recording inbox has learned from earlier games.
  class Pipeline
    STREAMS_DIR = Recordings::STREAMS_DIR
    # The same test as scout_watch.py's finished(): a recording is over once streamlink has closed it and it's been quiet
    # GRACE_MINUTES (STUCK_MINUTES if streamlink still holds it; IDLE_MINUTES when the open files can't be listed). A
    # broadcast twitch_vods.py downloaded is over as soon as it's there.
    GRACE_MINUTES = 1
    STUCK_MINUTES = 30
    IDLE_MINUTES = 5
    DOWNLOADS = STREAMS_DIR.join(".twitch_vods.json")
    SCOUT_LOCK = STREAMS_DIR.join(".scout.lock")
    SCOUT_LOG = Pathname("/tmp/ncaa-scout.log")
    PUBLISH_LOCK = Rails.root.join("tmp", "youtube_publish.lock")
    PUBLISH_LOG = Rails.root.join("log", "youtube_publish.log")
    RECENT_DAYS = 3

    def initialize(game)
      @game = game
    end

    def call
      {
        channels: channels,
        recordings: candidates.map { |recording| recording.except(:path) },
        current: current&.dig(:id),
        stages: [ recording_stage, scout_stage, attach_stage, video_stage("highlights"), video_stage("full") ],
        publishing: publishing?,
        checking_twitch: checking_twitch?
      }
    end

    private

    def summary
      @game.scoring_summary
    end

    def attached_source
      summary&.dig("source")
    end

    def season
      @game.week.season
    end

    def channels
      @channels ||= begin
        from_coaches = CollegeSeason.where(season_id: season.id, college_id: college_ids).includes(:coach)
                                    .filter_map { |college_season| college_season.coach&.twitch_name.presence }
        learned = Inbox.new(season.dynasty).channel_colleges.select { |_channel, college_id| college_ids.include?(college_id) }.keys
        (from_coaches + learned + [ attached_source&.split("/")&.first ]).compact.uniq
      end
    end

    def college_ids
      [ @game.home_college_id, @game.away_college_id ]
    end

    # This game's recordings: the attached one, or each channel's recent recordings made after its newest one attached
    # to another game (an older one belongs to an earlier game, unless its final score is this game's: see Inbox).
    def candidates
      @candidates ||= if attached_source
        [ recording_json(STREAMS_DIR.join("#{attached_source}.ts")) ].compact
      else
        cutoff = RECENT_DAYS.days.ago
        channels.flat_map do |channel|
          newest_other = newest_attached_elsewhere(channel)
          Dir[STREAMS_DIR.join(channel, "*.ts")].filter_map do |path|
            id = "#{channel}/#{File.basename(path, '.ts')}"
            start = started_at(id)
            next if start.nil? || start < cutoff || attached_elsewhere.include?(id)
            next if newest_other && start <= newest_other && !final_score_matches?(path)

            recording_json(Pathname(path))
          end
        end.sort_by { |recording| recording[:started_at] }.reverse
      end
    end

    def final_score_matches?(path)
      report = scout_report(Pathname(path).sub_ext(""))
      report.present? && report["scoring"].present? && recordings_helper.matches?(report)
    end

    def attached_elsewhere
      @attached_elsewhere ||= Game.where.not(id: @game.id).where.not(scoring_summary: nil).pluck(:scoring_summary).map { |s| s["source"] }
    end

    def newest_attached_elsewhere(channel)
      attached_elsewhere.select { |source| source.start_with?("#{channel}/") }.filter_map { |source| started_at(source) }.max
    end

    # The recording this game is waiting on: the attached one, else the oldest one still in play (not dismissed or
    # skipped, and not scouted to a different final score). Recordings are attached in the order they were made, so when
    # a coach goes live for their next game before this one is attached, the newer stream is that next game's.
    def current
      @current ||= candidates.reverse.find { |recording| %w[dismissed skipped other_game no_plays].exclude?(recording[:state]) }
    end

    def recording_json(path)
      return unless path.file?

      id = path.to_s.delete_prefix("#{STREAMS_DIR}/").delete_suffix(".ts")
      start = started_at(id)
      base = path.sub_ext("")
      report = scout_report(base)
      state = recording_state(base, path, report)
      tally = recordings_helper.tally(report) if report&.dig("scoring")
      {
        id: id, path: path, channel: id.split("/").first, started_at: start&.iso8601,
        minutes: start && ((path.mtime - start) / 60).round, gigabytes: (path.size / 1e9).round(2),
        state: state, teams: report&.dig("teams"), plays: tally&.dig(:plays),
        final_score: final_score(report, tally), last_play_touchdown: tally&.dig(:last_play_touchdown)
      }
    end

    def recording_state(base, path, report)
      return "dismissed" if file(base, "scout.dismissed").exist?
      return "skipped" if file(base, "scout.skip").exist?
      return "recording" if live?(path)
      return "scouting" if scouting?(path)
      return "waiting" unless report && file(base, "keyplays.json").exist? && file(base, "edges.json").exist?
      return "no_plays" if report["scoring"].blank?
      return "other_game" if box_score? && orientation(report).nil?

      "scouted"
    end

    def file(base, extension)
      Pathname("#{base}.#{extension}")
    end

    def scout_report(base)
      path = file(base, "scout.json")
      JSON.parse(path.read) if path.exist?
    rescue JSON::ParserError
      nil
    end

    # The watcher logs "scouting <path>" before each recording and holds its lock until the whole batch is done.
    def scouting?(path)
      return false unless SCOUT_LOCK.exist? && SCOUT_LOG.exist?

      last = File.foreach(SCOUT_LOG).grep(/\Ascouting /).last
      last && File.expand_path(last.delete_prefix("scouting ").strip) == path.to_s
    end

    def box_score?
      @game.college_game_stats.size == 2
    end

    def recordings_helper
      @recordings_helper ||= Recordings.new(@game)
    end

    def orientation(report)
      recordings_helper.send(:orientation, report)
    end

    # [away, home] when the scoreboard's sides are known, else as read (left, right).
    def final_score(report, tally)
      score = tally&.dig(:final_score)
      return unless score

      home_is_left = box_score? ? orientation(report) : Recordings::PROVISIONAL_HOME_IS_LEFT
      home_is_left ? score.reverse : score
    end

    # The recorder names files by their start in this Mac's local time.
    def started_at(id)
      Time.strptime(id.split("/").last, "%Y-%m-%d_%H-%M-%S")
    rescue ArgumentError
      nil
    end

    def stage(key, label, status, detail)
      { key: key, label: label, status: status, detail: detail }
    end

    def recording_stage
      recording = current
      return missing_recording_stage unless recording

      if recording[:state] == "recording"
        stage("recording", "Recording", "active", "Live on #{recording[:channel]}, #{recording[:minutes]} min so far.")
      else
        stage("recording", "Recording", "done", "#{recording[:id]}: #{recording[:minutes]} min, #{recording[:gigabytes]} GB.")
      end
    end

    def missing_recording_stage
      if (part = downloading)
        return stage("recording", "Recording", "active", "Downloading #{part.dirname.basename}'s saved broadcast from Twitch, #{(part.size / 1e9).round(2)} GB so far.")
      end

      nothing = "Nothing recorded yet from #{channels.join(', ').presence || 'this game\'s coaches (no Twitch channel known)'}."
      note = checking_twitch? ? "Checking Twitch for saved broadcasts now." : last_check_note
      stage("recording", "Recording", "pending", [ nothing, note ].compact.join(" "))
    end

    def checking_twitch?
      return @checking_twitch if defined?(@checking_twitch)

      @checking_twitch = StreamCheck.running?
    end

    # The saved broadcast being downloaded for this game, if any (a leftover part file has no run behind it).
    def downloading
      return unless checking_twitch?

      channels.flat_map { |channel| Dir[STREAMS_DIR.join(channel, "*.ts.part")] }.map { |path| Pathname(path) }.select do |path|
        channel = path.dirname.basename.to_s
        start = started_at("#{channel}/#{path.basename('.ts.part')}")
        newest_other = newest_attached_elsewhere(channel)
        start && start >= RECENT_DAYS.days.ago && (newest_other.nil? || start > newest_other)
      end.max_by(&:mtime)
    end

    # What the last look at Twitch found for this game's channels. With nothing listed for any coach it's the network:
    # without a US VPN Twitch lists no saved broadcasts in some countries, and gives no error.
    def last_check_note
      result = StreamCheck.last_result
      return unless result && channels.any?

      mine = result["channels"].slice(*channels)
      failed = mine.values.filter_map { |found| found["failed"] }.first
      finding = if result["error"] then "the check failed (#{result['error']})"
      elsif failed then "the download failed (#{failed}). Is the US VPN on?"
      elsif mine.empty? then "this channel isn't in twitch-recorder.sh's list"
      elsif mine.values.any? { |found| found["live"] } then "still live; it downloads once the stream ends"
      elsif result["channels"].values.sum { |found| found["listed"] }.zero? then "Twitch lists no saved broadcasts for any coach. Is the US VPN on?"
      elsif mine.values.sum { |found| found["listed"] }.zero? then "Twitch lists no saved broadcasts for this channel"
      else "no new saved broadcast"
      end
      "Last checked #{Time.parse(result['finished_at']).localtime.strftime('%-I:%M %p')}: #{finding.sub(/(?<![.?])\z/, '.')}"
    end

    def live?(path)
      return false if downloaded.include?(path.to_s)

      limit = if being_recorded.nil? then IDLE_MINUTES
      elsif being_recorded.include?(path.realpath.to_s) then STUCK_MINUTES
      else GRACE_MINUTES
      end
      path.mtime > limit.minutes.ago
    end

    # Paths of the recordings twitch_vods.py downloaded from Twitch.
    def downloaded
      @downloaded ||= JSON.parse(DOWNLOADS.read).values.filter_map { |video| STREAMS_DIR.join(video["file"]).to_s if video["status"] == "downloaded" && video["file"] }.to_set
    rescue SystemCallError, JSON::ParserError
      @downloaded = Set.new
    end

    # Real paths of the .ts files a streamlink process has open, or nil when that can't be told.
    def being_recorded
      return @being_recorded if defined?(@being_recorded)

      @being_recorded = begin
        ps, ok = Open3.capture2("ps", "-axo", "pid=,command=")
        pids = ps.lines.select { |line| line.include?("bin/streamlink") }.map { |line| line.split.first }
        if !ok.success? then nil
        elsif pids.empty? then Set.new
        else
          out, = Open3.capture2("lsof", "-a", "-p", pids.join(","), "-Fn")
          out.lines.map(&:chomp).select { |l| l.start_with?("n") && l.end_with?(".ts") }.map { |l| File.realpath(l[1..]) rescue l[1..] }.to_set
        end
      rescue SystemCallError
        nil
      end
    end

    def scout_stage
      return stage("scout", "Read scoreboard", "done", "Read.") if attached_source && current.nil?

      recording = current
      case recording&.dig(:state)
      when nil, "recording" then stage("scout", "Read scoreboard", "pending", "Starts about a minute after the stream ends.")
      when "waiting" then stage("scout", "Read scoreboard", "pending", scout_wait_note)
      when "scouting" then stage("scout", "Read scoreboard", "active", "Reading the scoreboard and every play, then the game's end.")
      else stage("scout", "Read scoreboard", "done", "#{recording[:plays]} scoring plays, final #{recording[:final_score]&.join('-')}#{' (last touchdown came on the final play)' if recording[:last_play_touchdown]}.")
      end
    end

    # The watcher holds its lock while it reads other recordings, and takes this one next.
    def scout_wait_note
      return "Up next, once the recording being read now is done." if SCOUT_LOCK.exist?

      "Starting now. If it doesn't, the watcher checks again every 5 minutes."
    end

    def attach_stage
      if summary
        notes = [ summary["verified"] ? "plays add up to the final" : "plays don't add up to the final", ("provisional until the box score is saved" if summary["provisional"]) ].compact
        return stage("attach", "Scoring summary", "done", "#{attached_source} (#{notes.join('; ')}).")
      end

      if current&.dig(:state) == "scouted"
        stage("attach", "Scoring summary", "ready", "#{current[:id]} is ready to attach.")
      else
        stage("attach", "Scoring summary", "pending", "Waiting for a scouted recording.")
      end
    end

    def video_stage(kind)
      key, label = kind == "full" ? [ "full", "Full game" ] : [ "highlights", "Highlights" ]
      video = @game.game_videos.find { |v| v.kind == kind }
      return stage(key, label, "done", video.provider == "youtube" ? "https://youtu.be/#{video.source}" : video.source) if video
      return stage(key, label, "pending", "Starts after the scoring summary is attached.") unless summary

      built = kind == "highlights" && Highlights::Builder::OUTPUT_DIR.join("game-#{@game.id}.mp4").exist?
      failure = last_publish_line(kind)
      if publishing?
        stage(key, label, "active", built ? "Built; uploading to YouTube." : (kind == "full" ? "Uploading (after the highlights)." : "Cutting clips."))
      elsif youtube_signed_out?
        stage(key, label, "failed", "YouTube sign-in expired. Run bin/rails youtube:authorize, then publish again.")
      elsif failure
        stage(key, label, "failed", failure)
      else
        stage(key, label, "pending", built ? "Built, not uploaded yet (run rake youtube:publish_pending)." : "Not started (run rake youtube:publish_pending).")
      end
    end

    # The publish run holds an exclusive flock for as long as it runs.
    def publishing?
      return @publishing if defined?(@publishing)

      @publishing = PUBLISH_LOCK.exist? && File.open(PUBLISH_LOCK) do |lock|
        acquired = lock.flock(File::LOCK_EX | File::LOCK_NB)
        lock.flock(File::LOCK_UN) if acquired
        !acquired
      end
    end

    # The last publish run died on Google refusing the refresh token (it expires after 7 days while the OAuth app is in
    # "Testing"); nothing uploads until someone signs in again.
    def youtube_signed_out?
      return @youtube_signed_out if defined?(@youtube_signed_out)

      lines = PUBLISH_LOG.exist? ? File.foreach(PUBLISH_LOG).to_a : []
      refused = lines.rindex { |line| line.include?("invalid_grant") }
      uploaded = lines.rindex { |line| line.start_with?("UPLOADED") }
      @youtube_signed_out = !refused.nil? && (uploaded.nil? || refused > uploaded)
    end

    # The newest SKIP/Stopped/abort line about this game from the publish log, if that's the last word on it.
    def last_publish_line(kind)
      return unless PUBLISH_LOG.exist?

      lines = File.foreach(PUBLISH_LOG).select { |line| line.match?(/\b#{@game.id} /) || line.include?("game #{@game.id}") }
      last = lines.last&.strip
      last if last&.match?(/\A(SKIP|Stopped at|ffmpeg failed)/) && (kind == "highlights" || !last.start_with?("SKIP"))
    end
  end
end
