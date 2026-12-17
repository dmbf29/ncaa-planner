# The last read of a script before it's voiced, done by Claude Code on this Mac (see ClaudeCode). It fixes what
# Podcast::FactChecker keeps missing (see
# script_editor_checklist.md) and works in the person's own notes about the games. The whole edited script comes back
# and is checked here before it replaces anything.
#
# Env: PODCAST_EDIT_MODEL, PODCAST_AUTO_EDIT=0 (skip the edit).
module Podcast
  class ScriptEditor
    Result = Struct.new(:lines, :report, keyword_init: true)
    class Error < StandardError; end

    CHECKLIST = Rails.root.join("app/services/podcast/script_editor_checklist.md")
    LINE = /\A(ARLIS|TY): \S/
    # An edit that shrinks or grows the script by more than this is a rewrite or a cut-off reply, not an edit.
    SIZE_RANGE = (0.85..1.15)

    # Deployed servers have no Claude Code login, so there the edit is left out.
    def self.enabled?
      ENV["PODCAST_AUTO_EDIT"] != "0" && ClaudeCode.available?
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

      ClaudeCode.ask(request, system: CHECKLIST.read, model: ENV.fetch("PODCAST_EDIT_MODEL", Llm::MODEL))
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
  end
end
