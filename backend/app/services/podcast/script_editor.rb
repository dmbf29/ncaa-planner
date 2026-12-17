require "open3"
require "json"

# The last read of a script before it's voiced, done by Claude Code in headless mode (`claude -p`) on this Mac, so it
# runs on the Claude Code login's plan instead of API credits. It fixes what Podcast::FactChecker keeps missing (see
# script_editor_checklist.md) and works in the person's own notes about the games. It gets no tools: the sources and
# script go in on stdin and the whole edited script comes back, which is checked here before it replaces anything.
#
# Env: CLAUDE_BIN (which claude to run), PODCAST_EDIT_MODEL, PODCAST_AUTO_EDIT=0 (skip the edit).
module Podcast
  class ScriptEditor
    Result = Struct.new(:lines, :report, keyword_init: true)
    class Error < StandardError; end

    CHECKLIST = Rails.root.join("app/services/podcast/script_editor_checklist.md")
    MODEL = "claude-sonnet-5-5".freeze
    TIMEOUT = 15 * 60
    LINE = /\A(ARLIS|TY): \S/
    # An edit that shrinks or grows the script by more than this is a rewrite or a cut-off reply, not an edit.
    SIZE_RANGE = (0.85..1.15)

    # Deployed servers have no Claude Code login, so there the edit is left out.
    def self.enabled?
      ENV["PODCAST_AUTO_EDIT"] != "0" && !Rails.env.production?
    end

    def initialize(script_path:, source_paths:, notes: nil)
      @script = File.readlines(script_path, chomp: true).map(&:strip).reject(&:empty?)
      @source_paths = source_paths
      @notes = notes.to_s.strip
    end

    # One retry, told what was wrong with the first reply. Doubled speakers that survive it are reported, not fatal.
    def call
      problems = []
      2.times do |attempt|
        result = parse(ask(problems))
        problems = problems_with(result)
        return result if problems.empty?
        next if attempt.zero?
        raise Error, "The edited script was rejected: #{problems.join('; ')}" unless problems == [ doubles_problem(result) ]

        result.report += "\n- Check: #{problems.first}"
        return result
      end
    end

    private

    def ask(problems)
      request = [
        *@source_paths.map { |path| "<source name=\"#{File.basename(path)}\">\n#{File.read(path)}\n</source>" },
        ("<producer_notes>\n#{@notes}\n</producer_notes>" if @notes.present?),
        "<script>\n#{@script.join("\n")}\n</script>",
        ("Your last reply was rejected: #{problems.join('; ')}. Edit the script above again." if problems.any?)
      ].compact.join("\n\n")

      run(request)
    end

    def parse(reply)
      script = reply[/<script>\s*\n(.*?)\n\s*<\/script>/m, 1] or raise Error, "The reply had no complete script: #{reply.strip.truncate(300)}"
      Result.new(lines: script.lines.map(&:strip).reject(&:empty?),
                 report: reply[/<report>\s*\n(.*?)\n\s*<\/report>/m, 1].to_s.strip)
    end

    def problems_with(result)
      bad = result.lines.reject { |line| line.match?(LINE) }
      ratio = result.lines.join(" ").split.size.fdiv([ @script.join(" ").split.size, 1 ].max)
      [
        ("#{bad.size} lines don't start with \"ARLIS: \" or \"TY: \"" if bad.any?),
        ("it is #{(ratio * 100).round}% of the original's length" unless SIZE_RANGE.cover?(ratio)),
        doubles_problem(result)
      ].compact
    end

    def doubles_problem(result)
      doubled = result.lines.each_cons(2).find { |a, b| a[LINE, 1] == b[LINE, 1] }
      "the same host speaks twice in a row at \"#{doubled.last.truncate(80)}\"" if doubled
    end

    # A bare environment: an ANTHROPIC_API_KEY (dotenv loads one) would make claude bill the API instead of the plan.
    # Run from an empty folder so no project instructions or memory are picked up.
    def run(request)
      env = { "HOME" => Dir.home, "USER" => ENV["USER"].to_s, "LANG" => "en_US.UTF-8",
              "PATH" => [ File.dirname(command.first), "/usr/bin", "/bin" ].join(":") }
      args = [ "-p", "--model", ENV.fetch("PODCAST_EDIT_MODEL", MODEL), "--tools", "", "--strict-mcp-config",
               "--setting-sources", "", "--no-session-persistence", "--output-format", "json",
               "--system-prompt", CHECKLIST.read ]

      Dir.mktmpdir("script-edit") do |dir|
        Open3.popen3(env, *command, *args, unsetenv_others: true, chdir: dir, pgroup: true) do |stdin, stdout, stderr, process|
          out = Thread.new { stdout.read }
          err = Thread.new { stderr.read }
          writer = Thread.new do
            stdin.write(request)
            stdin.close
          rescue Errno::EPIPE
            nil # it quit early; its output says why
          end
          unless process.join(TIMEOUT)
            Process.kill("KILL", -process.pid)
            raise Error, "claude didn't finish within #{TIMEOUT / 60} minutes"
          end
          writer.join
          reply(out.value.force_encoding("UTF-8"), err.value.force_encoding("UTF-8"), process.value)
        end
      end
    end

    def reply(stdout, stderr, status)
      data = JSON.parse(stdout)
      raise Error, "claude failed: #{data['result'].to_s.truncate(300)}" if data["is_error"] || !status.success?

      data["result"].to_s
    rescue JSON::ParserError
      raise Error, "claude failed (#{status.exitstatus}): #{(stderr.presence || stdout).strip.last(300)}"
    end

    # CLAUDE_BIN, a native install, or the newest nvm Node's copy. It's run directly (newer copies are a native
    # binary, not a script), with its folder first on PATH so an older script copy finds its own Node.
    def command
      @command ||= begin
        native = [ ENV["CLAUDE_BIN"], "#{Dir.home}/.local/bin/claude", "#{Dir.home}/.claude/local/claude" ]
                 .compact_blank.find { |file| File.executable?(file) }
        native ? [ native ] : nvm_command or raise Error, "Claude Code wasn't found. Set CLAUDE_BIN in backend/.env."
      end
    end

    def nvm_command
      dirs = Dir["#{Dir.home}/.nvm/versions/node/v*/bin"].select { |dir| File.exist?("#{dir}/claude") }
      dir = dirs.max_by { |path| Gem::Version.new(path[/node\/v([\d.]+)/, 1]) }
      [ "#{dir}/claude" ] if dir && Gem::Version.new(dir[/node\/v([\d.]+)/, 1]) >= Gem::Version.new("18")
    end
  end
end
