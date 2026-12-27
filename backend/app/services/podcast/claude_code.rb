require "open3"
require "json"
require "tmpdir"

# Headless Claude Code (`claude -p`) on this Mac, so the episode's and the game narratives' Claude calls run
# on the Claude Code login's plan instead of API credits. It gets no tools: the whole request goes in on stdin and the reply comes back as text.
#
# Env: CLAUDE_BIN (which claude to run).
module Podcast
  module ClaudeCode
    class Error < StandardError; end

    TIMEOUT = 15 * 60

    module_function

    # Deployed servers have no Claude Code login.
    def available?
      !Rails.env.production?
    end

    # A failed call (a dropped connection, an overloaded model) is tried once more; a hung one isn't.
    # With a JSON schema the reply is a Hash that fits it, otherwise text.
    def ask(request, system:, model:, schema: nil)
      attempts = 0
      begin
        run(request, system, model, schema)
      rescue Error => e
        raise if (attempts += 1) > 1 || e.message.include?("didn't finish")

        $stderr.puts "[claude] #{e.message}; trying once more"
        sleep 10
        retry
      end
    end

    # A bare environment: an ANTHROPIC_API_KEY (dotenv loads one) would make claude bill the API instead of the plan.
    # Run from an empty folder so no project instructions or memory are picked up.
    def run(request, system, model, schema = nil)
      env = { "HOME" => Dir.home, "USER" => ENV["USER"].to_s, "LANG" => "en_US.UTF-8",
              "PATH" => [ File.dirname(command), "/usr/bin", "/bin" ].join(":") }
      args = [ "-p", "--model", model, "--tools", "", "--strict-mcp-config", "--setting-sources", "",
               "--no-session-persistence", "--output-format", "json", "--system-prompt", system ]
      args.push("--json-schema", schema.to_json) if schema

      Dir.mktmpdir("claude-code") do |dir|
        Open3.popen3(env, command, *args, unsetenv_others: true, chdir: dir, pgroup: true) do |stdin, stdout, stderr, process|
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
          reply(out.value.force_encoding("UTF-8"), err.value.force_encoding("UTF-8"), process.value, model, structured: schema.present?)
        end
      end
    end

    def reply(stdout, stderr, status, model, structured: false)
      data = JSON.parse(stdout)
      raise Error, "claude failed: #{data['result'].to_s.truncate(300)}" if data["is_error"] || !status.success?

      usage = data["usage"].to_h
      Rails.logger.info("[LLM] claude-code #{model} in=#{usage['input_tokens']} out=#{usage['output_tokens']} " \
                        "#{(data['duration_ms'].to_i / 1000.0).round(1)}s")
      return data["result"].to_s unless structured

      data["structured_output"] or raise Error, "claude's reply didn't fit the schema: #{data['result'].to_s.truncate(300)}"
    rescue JSON::ParserError
      raise Error, "claude failed (#{status.exitstatus}): #{(stderr.presence || stdout).strip.last(300)}"
    end

    # CLAUDE_BIN, a native install, or the newest nvm Node's copy. It's run directly (newer copies are a native
    # binary, not a script), with its folder first on PATH so an older script copy finds its own Node.
    def command
      native = [ ENV["CLAUDE_BIN"], "#{Dir.home}/.local/bin/claude", "#{Dir.home}/.claude/local/claude" ]
               .compact_blank.find { |file| File.executable?(file) }
      native || nvm_command or raise Error, "Claude Code wasn't found. Set CLAUDE_BIN in backend/.env."
    end

    def nvm_command
      version = ->(dir) { Gem::Version.new(dir[/node\/v([\d.]+)/, 1]) }
      dir = Dir["#{Dir.home}/.nvm/versions/node/v*/bin"].select { |path| File.exist?("#{path}/claude") }.max_by(&version)
      "#{dir}/claude" if dir && version.call(dir) >= Gem::Version.new("18")
    end
  end
end
