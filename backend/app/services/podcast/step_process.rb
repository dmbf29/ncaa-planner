require "json"
require "open3"
require "rbconfig"

# Runs one PodcastEpisodeJob in a process of its own on this Mac, apart from the web server. A step takes up to half an
# hour, and in development a job inside the server blocks code reloading: after any backend edit every request waited
# until the episode was done. On its own, a step also survives a server restart.
#
# The process is `rake podcast:run_step` (which calls .perform), writing to log/podcast_steps.log. EpisodeStatus keeps
# its pid, which is how the Export page knows the step is still going (.alive?) and how Stop ends it (.stop).
module Podcast
  module StepProcess
    TASK = "podcast:run_step".freeze
    ARGUMENTS = "PODCAST_STEP".freeze
    LOG = Rails.root.join("log/podcast_steps.log")

    # Jobs a step enqueues (the YouTube upload, the Spotify link) and their later retries. The default adapter would
    # drop them when the process ends, so they're kept here and run by .perform before it does.
    class FollowUps
      def initialize = @waiting = []
      def enqueue(job) = @waiting << [ Time.current.to_f, job ]
      def enqueue_at(job, timestamp) = @waiting << [ timestamp, job ]

      def run
        while (due = @waiting.min_by(&:first))
          @waiting.delete(due)
          at, job = due
          sleep([ at - Time.current.to_f, 0 ].max)
          begin
            ActiveJob::Base.execute(job.serialize)
          rescue StandardError => e
            warn "[podcast] #{job.class} failed: #{e.class}: #{e.message}"
          end
        end
      end
    end

    module_function

    # The server's own jobs are fine where code is never reloaded.
    def separate? = Rails.env.development?

    # Starts the step and returns its pid. Its own process group keeps Ctrl-C in the server's terminal from ending it.
    def start(**arguments)
      pid = Process.spawn({ ARGUMENTS => JSON.generate(arguments) }, RbConfig.ruby, Rails.root.join("bin/rails").to_s, TASK,
                          chdir: Rails.root.to_s, pgroup: true, in: File::NULL, out: [ LOG.to_s, "a" ], err: [ :child, :out ])
      Process.detach(pid)
      pid
    end

    # Inside the step's process.
    def perform
      arguments = JSON.parse(ENV.fetch(ARGUMENTS), symbolize_names: true)
      puts "\n[podcast] #{Time.current.iso8601} #{arguments.slice(:year, :slug, :step).values.join(' ')} (pid #{Process.pid})"
      Rails.application.eager_load! # so code edited while the step runs isn't mixed into it
      follow_ups = FollowUps.new
      ActiveJob::Base.queue_adapter = follow_ups
      PodcastEpisodeJob.perform_now(**arguments)
      follow_ups.run
    end

    # A pid can be given to another program once its process is gone, so what it's running is checked too.
    def alive?(pid)
      return false unless pid

      command, = Open3.capture2("ps", "-o", "command=", "-p", pid.to_i.to_s)
      command.include?(TASK)
    end

    # Ends the step and everything it started (claude, ffmpeg, Chrome). The step goes first and without warning, so it
    # can't report a killed ffmpeg as its own failure. Returns false when it wasn't running.
    def stop(pid)
      return false unless alive?(pid)

      [ pid, *descendants(pid) ].each do |id|
        Process.kill("KILL", id)
      rescue Errno::ESRCH
        nil # already gone
      end
      true
    end

    def descendants(pid)
      table, = Open3.capture2("ps", "-axo", "pid=,ppid=")
      children = table.lines.map { |line| line.split.map(&:to_i) }.group_by(&:last).transform_values { |rows| rows.map(&:first) }
      found = [ pid ]
      found.each { |id| found.concat(children.fetch(id, [])) }
      found.drop(1)
    end
  end
end
