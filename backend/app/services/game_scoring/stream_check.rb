module GameScoring
  # Local-only: runs the saved-broadcast downloader (tools/scouting/twitch_vods.py) now instead of waiting for its
  # 10-minute schedule, e.g. after turning on the US VPN that Twitch's saved broadcasts need from some countries. It
  # covers every coach's channel, the same as a scheduled run. What the last run found is in streams/.twitch_check.json.
  module StreamCheck
    ROOT = Rails.root.join("..")
    PYTHON = Rails.root.join("tools/roster_video/venv/bin/python")
    SCRIPT = ROOT.join("tools/scouting/twitch_vods.py").expand_path
    LOG = "/tmp/ncaa-twitch-vods.log" # the scheduled run's log
    LOCK = Recordings::STREAMS_DIR.join(".twitch_vods.lock")
    RESULT = Recordings::STREAMS_DIR.join(".twitch_check.json")

    class Error < StandardError; end

    module_function

    # Does nothing when a run is already going (it may be downloading).
    def start
      return if running?

      LOCK.delete if LOCK.exist? # left by a run that was cut short; the script would wait 3 hours on it
      Process.detach(Process.spawn(PYTHON.to_s, SCRIPT.to_s, out: [ LOG, "a" ], err: [ :child, :out ], pgroup: true))
    rescue SystemCallError => e
      raise Error, "Couldn't start the Twitch check: #{e.message}"
    end

    def running?
      out, status = Open3.capture2("ps", "-axo", "command=")
      status.success? && out.lines.any? { |line| line.match?(%r{\A\S*python\S*\s+\S*twitch_vods\.py}i) }
    end

    # { "finished_at", "error", "channels" => { name => { "listed", "live", "failed" } } }, or nil before the first run.
    def last_result
      JSON.parse(RESULT.read) if RESULT.exist?
    rescue JSON::ParserError
      nil
    end
  end
end
