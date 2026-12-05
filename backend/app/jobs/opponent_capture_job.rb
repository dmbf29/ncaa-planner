require "open3"

# Reads the team cards saved by a live opponent-picker capture (OpponentCapture::Session) on this Mac, with no AI call.
# Same result shape as OpponentVideoJob ({"cards": [...]}), so #week_video_status serves both.
class OpponentCaptureJob < ApplicationJob
  queue_as :default

  SCRIPT = Rails.root.join("../tools/capture/read_card_video.py").expand_path

  def perform(token:, paths:)
    AnalysisStatus.progress!(token, { stage: "starting" })
    stdout = +""
    stderr_tail = []
    status = Open3.popen3(RosterVideoJob::PYTHON, "-W", "ignore", SCRIPT.to_s, "--images", *paths) do |stdin, out, err, wait|
      stdin.close
      reader = Thread.new { out.each_line { |line| stdout << line } }
      err.each_line do |line|
        if (m = line.match(/\Aprogress read (\d+) (\d+)/))
          AnalysisStatus.progress!(token, { stage: "reading", done: m[1].to_i, total: m[2].to_i })
        else
          stderr_tail = (stderr_tail << line.strip).last(5)
        end
      end
      reader.join
      wait.value
    end
    return AnalysisStatus.failed!(token, "Reading the capture failed: #{stderr_tail.last(3).join(' | ')}") unless status.success?

    AnalysisStatus.complete!(token, JSON.parse(stdout))
  rescue StandardError => e
    AnalysisStatus.failed!(token, "Reading the capture failed: #{e.message}")
  end
end
