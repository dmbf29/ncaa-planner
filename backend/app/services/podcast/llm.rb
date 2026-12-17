# The chat the episode pipeline writes with: Claude Code on this Mac (see ClaudeCode), or the Claude API through
# RubyLLM on a deployed server or with PODCAST_LLM=api. Both answer `with_instructions(...)` and `ask(...).content`,
# and remember the conversation for a follow-up ask.
#
# Env: PODCAST_LLM=api, PODCAST_CLAUDE_MODEL (Claude Code's model; a model passed in wins).
module Podcast
  module Llm
    MODEL = "claude-sonnet-5-5".freeze

    Reply = Struct.new(:content)

    module_function

    def api?
      ENV["PODCAST_LLM"] == "api" || !ClaudeCode.available?
    end

    def chat(model = nil)
      return (model ? RubyLLM.chat(model: model) : RubyLLM.chat) if api?

      Chat.new(model || ENV.fetch("PODCAST_CLAUDE_MODEL", MODEL))
    end

    # `claude -p` takes one request at a time, so a follow-up carries the exchange before it.
    class Chat
      def initialize(model)
        @model = model
        @instructions = ""
        @history = []
      end

      def with_instructions(instructions)
        @instructions = instructions
        self
      end

      def ask(request)
        earlier = @history.map { |asked, replied| "#{asked}\n\n<your_previous_reply>\n#{replied}\n</your_previous_reply>" }
        content = ClaudeCode.ask([ *earlier, request ].join("\n\n"), system: @instructions, model: @model)
        @history << [ request, content ]
        Reply.new(content)
      end
    end
  end
end
