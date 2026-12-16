require "tmpdir"

module Highlights
  # Local-only: cuts a short highlights video out of a game's stream recording. Every moment is a clip around a logged video
  # time, and clips that overlap are merged, then joined in game order.
  #
  # When the game's summary was built from the recording's play-by-play log (GameScoring::PlayLog, `play_log` in the
  # summary), every moment is one play, cut from just before its snap to just after its whistle, so no play-call screens:
  # every score and turnover, every 4th-down conversion or stop, and every big gain.
  #
  # Older summaries have two sources of moments:
  #   * scoring plays, from the scouting report next to the recording (see GameScoring::Recordings). The scoreboard changes
  #     just after the play, during the extra-point screen, so the clip starts well before the logged time.
  #   * turnovers, from the "turnovers" stored in the same summary (GameScoring::Turnovers, found by tools/scouting/key_plays.py).
  #     They are logged while the play happens, so these clips start closer and run longer.
  class Builder
    Error = Class.new(StandardError)

    Moment = Struct.new(:offset, :label)

    OUTPUT_DIR = GameScoring::Recordings::STREAMS_DIR.join("highlights")

    # Seconds of video kept before and after the logged time.
    SCORE_PADDING = { lead: 18, tail: 6 }.freeze
    TURNOVER_PADDING = { "Fumble" => { lead: 8, tail: 12 }, "Turnover" => { lead: 10, tail: 12 } }.freeze

    # YouTube turns "0:00 ..." lines into chapters, so every moment gets its own time in the highlights video.
    def self.description(game, moments)
      week = game.week
      what = game.scoring_summary&.dig("play_log") ? "scores, turnovers, 4th downs and big plays" : "scoring plays and turnovers"
      header = "#{game.away_college.name} at #{game.home_college.name}, #{week.season.year} #{week.name || "Week #{week.number}"}: #{what}."
      chapters = moments.map { |moment| format("%d:%02d %s", moment.offset / 60, moment.offset % 60, moment.label) }
      [ header, *chapters ].join("\n")
    end

    # lead/tail override the padding around scoring plays.
    def initialize(game, lead: SCORE_PADDING[:lead], tail: SCORE_PADDING[:tail], turnovers: true)
      @game = game
      @score_padding = { lead: lead, tail: tail }
      @turnovers = turnovers
    end

    # Writes the highlights mp4 to `output`; returns the moments (offset in the new video + a text line) for chapters.
    def call(output)
      raise Error, "Game #{@game.id} has no scoring summary to cut highlights from." if @game.scoring_summary.blank?
      raise Error, "No recording at #{recording}." unless recording.file?
      raise Error, "No scouting report at #{report_path}." unless report_path.file? || play_log

      windows = merged_windows
      FileUtils.mkdir_p(File.dirname(output))
      Dir.mktmpdir("highlights") do |dir|
        clips = windows.each_with_index.map { |window, index| cut(window, File.join(dir, format("clip%02d.mp4", index))) }
        join(clips, dir, output)
      end
      moments(windows)
    end

    # The chapter list without cutting anything, for a highlights file that was built earlier.
    def moments_for_description
      moments(merged_windows)
    end

    # The clips, in order: [{ start:, finish:, events: [{ time:, label:, ... }] }] in recording seconds (Highlights::Classic
    # cuts and narrates them one by one).
    def windows
      @windows ||= merged_windows
    end

    # Cuts one clip of the recording (recording seconds) to `path`.
    def cut_clip(window, path)
      cut(window, path)
    end

    private

    def source
      @game.scoring_summary["source"]
    end

    def recording
      @recording ||= GameScoring::Recordings::STREAMS_DIR.join("#{source}.ts")
    end

    def report_path
      GameScoring::Recordings::STREAMS_DIR.join("#{source}.scout.json")
    end

    def report
      @report ||= JSON.parse(report_path.read)
    end

    def play_log
      return @play_log if defined?(@play_log)

      summary = @game.scoring_summary
      @play_log = summary["play_log"] && GameScoring::PlayLog.for(source, @game, summary.fetch("home_is_left"))
    end

    # Every play worth showing, from the play log, or else the scores and turnovers the summary logged.
    def events
      return play_log.moments(@game.scoring_summary) if play_log

      scores + turnover_events
    end

    # The summary's plays and the report's scoring entries are the same list in the same order.
    def scores
      @scores ||= begin
        entries = report["scoring"]
        plays = @game.scoring_summary["plays"]
        raise Error, "The saved scoring summary no longer matches the scouting report; re-attach it." unless entries.size == plays.size

        entries.zip(plays).map do |entry, play|
          time = entry["time"].to_f
          @score_padding.merge(time: time, label: label_for(play), tail: tail_for(entry, time))
        end
      end
    end

    # A touchdown's clip runs through the extra point or two-point try that follows (when game_edges.py found where it ends),
    # however long the celebration and replays before it took; otherwise the fixed tail.
    def tail_for(entry, time)
      conversion_end = edges.conversion_end(time) if entry["kind"] == "Touchdown"
      conversion_end ? [ conversion_end - time, @score_padding[:tail] ].max : @score_padding[:tail]
    end

    def edges
      @edges ||= GameScoring::Edges.new(source)
    end

    # Empty when the summary was attached before turnovers were stored (re-attach it) or none were found.
    def turnover_events
      return [] unless @turnovers

      (@game.scoring_summary["turnovers"] || []).filter_map do |event|
        padding = TURNOVER_PADDING[event["kind"]]
        padding&.merge(time: event["time"].to_f, label: label_for(event))
      end
    end

    def label_for(event)
      quarter = event["quarter"].to_i
      "#{quarter <= 4 ? "Q#{quarter}" : "OT#{quarter - 4}"} #{GameScoring::Formatter.line(@game.scoring_summary, event)}"
    end

    # [{ start:, finish:, events: [...] }, ...] in video order, overlapping windows merged.
    def merged_windows
      end_of_game = edges.final_end || (play_log ? 0 : report["duration_s"].to_f)
      # Anything logged after the game is over was read off the post-game menus.
      events.select { |event| !end_of_game.positive? || event[:time] < end_of_game }
                                .sort_by { |event| event[:time] }.each_with_object([]) do |event, windows|
        start = [ event[:time] - event[:lead], 0 ].max
        finish = event[:time] + event[:tail]
        finish = [ finish, end_of_game ].min if end_of_game.positive?
        if windows.last && start <= windows.last[:finish]
          windows.last[:finish] = [ windows.last[:finish], finish ].max
          windows.last[:events] << event
        else
          windows << { start: start, finish: finish, events: [ event ] }
        end
      end
    end

    def cut(window, path)
      seek, trim = GameScoring::Recordings.exact_seek(window[:start])
      run("ffmpeg", "-v", "error", "-y", *seek, "-i", recording.to_s, *trim, "-t", (window[:finish] - window[:start]).to_s,
          "-c:v", "libx264", "-preset", "veryfast", "-crf", "22", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "160k", path)
      path
    end

    def join(clips, dir, output)
      list = File.join(dir, "clips.txt")
      File.write(list, clips.map { |clip| "file '#{clip}'\n" }.join)
      run("ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", list, "-c", "copy", "-movflags", "+faststart", output.to_s)
    end

    def moments(windows)
      elapsed = 0.0
      windows.flat_map do |window|
        offset = elapsed
        elapsed += window[:finish] - window[:start]
        window[:events].map { |event| Moment.new(offset + [ event[:time] - event[:lead] - window[:start], 0 ].max, event[:label]) }
      end
    end

    def run(*command)
      system(*command) || raise(Error, "#{command.first} failed")
    end
  end
end
