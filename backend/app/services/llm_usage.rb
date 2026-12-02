# Token and dollar accounting for every paid AI call. Claude calls arrive as RubyLLM's "chat.ruby_llm" events; the
# Gemini voice calls go straight over HTTP, so they report themselves (record_gemini).
# Each call is logged as one line, always at list price (a free tier or promotional credit isn't subtracted):
#
#   [LLM] claude-sonnet-4-6 in=3210 out=412 cache_read=0 cache_write=0 $0.0158 2.1s
#
# in= leaves out the tokens read from or written to the prompt cache; the cost includes them.
#
# Wrap a unit of work in LlmUsage.track to also get a total for it (and the totals back):
#
#   usage = LlmUsage.track("game 1429") { ...many calls... }
#   # => [LLM] game 1429: 22 calls, in=70211 out=9120 cache_read=0 cache_write=0 $0.35
#
# Totals are per thread, which matches how jobs run (one thread, calls in sequence).
module LlmUsage
  Totals = Struct.new(:calls, :input_tokens, :output_tokens, :cache_read_tokens, :cache_write_tokens, :cost, keyword_init: true) do
    def to_h
      super.merge(cost: cost.round(4))
    end
  end

  def self.record(event)
    payload = event.payload
    response = payload[:response]
    return unless response.respond_to?(:tokens) && response.tokens

    model = payload[:model_info]
    cost = model ? model.cost_for(response.tokens).total.to_f : 0.0
    add(payload[:model], input: payload[:input_tokens].to_i, output: payload[:output_tokens].to_i,
                         cache_read: payload[:cached_tokens].to_i, cache_write: payload[:cache_creation_tokens].to_i,
                         cost: cost, seconds: event.duration / 1000.0)
  end

  # $ per 1M tokens. https://ai.google.dev/gemini-api/docs/pricing (the TTS price doubles on January 1, 2027)
  GEMINI_PRICES = {
    "gemini-3.8-flash-tts" => [ { until: Date.new(2026, 12, 31), input: 0.50, output: 9.00 }, { input: 1.00, output: 18.00 } ]
  }.freeze

  # `response` is the parsed Interactions API reply.
  def self.record_gemini(model, response, seconds:)
    safely(model) do
      usage = response["usage"]
      next unknown(model, "no usage in the response", seconds) unless usage

      input, output = usage.values_at("total_input_tokens", "total_output_tokens").map(&:to_i)
      price = GEMINI_PRICES[model]&.find { |rate| rate[:until].nil? || Date.current <= rate[:until] }
      cost = (input * price[:input] + output * price[:output]) / 1_000_000 if price
      add(model, input: input, output: output, cost: cost, seconds: seconds)
    end
  end

  # A nil cost (a model with no price here) is logged as unknown rather than as $0.
  def self.add(model, input:, output:, cost:, seconds:, cache_read: 0, cache_write: 0)
    return unknown(model, "no price for this model, in=#{input} out=#{output}", seconds) if cost.nil?

    Rails.logger.info(format("[LLM] %s in=%d out=%d cache_read=%d cache_write=%d $%.4f %.1fs", model, input, output, cache_read, cache_write, cost, seconds))

    totals = Thread.current[:llm_usage]
    return unless totals

    totals.calls += 1
    totals.input_tokens += input
    totals.output_tokens += output
    totals.cache_read_tokens += cache_read
    totals.cache_write_tokens += cache_write
    totals.cost += cost
  end
  private_class_method :add

  def self.unknown(model, reason, seconds)
    Rails.logger.warn(format("[LLM] %s cost unknown (%s) %.1fs", model, reason, seconds))
  end
  private_class_method :unknown

  # Accounting must never lose the audio or art that was just paid for.
  def self.safely(model)
    yield
  rescue StandardError => e
    Rails.logger.warn("[LLM] #{model} cost unknown (#{e.class}: #{e.message})")
  end
  private_class_method :safely

  # Runs the block, logs a summary line, and returns the Totals (the block's value is
  # discarded; use #track_with_result to keep it).
  def self.track(label, &block)
    track_with_result(label, &block).last
  end

  def self.track_with_result(label)
    previous = Thread.current[:llm_usage]
    totals = Thread.current[:llm_usage] = Totals.new(calls: 0, input_tokens: 0, output_tokens: 0, cache_read_tokens: 0, cache_write_tokens: 0, cost: 0.0)
    result = begin
      yield
    ensure
      Rails.logger.info(format("[LLM] %s: %d calls, in=%d out=%d cache_read=%d cache_write=%d $%.2f", label, totals.calls, totals.input_tokens,
                               totals.output_tokens, totals.cache_read_tokens, totals.cache_write_tokens, totals.cost))
    end
    [ result, totals ]
  ensure
    Thread.current[:llm_usage] = previous
  end
end
