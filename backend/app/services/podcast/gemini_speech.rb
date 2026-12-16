require "net/http"
require "json"
require "base64"

# Gemini multi-speaker TTS: voices a run of { speaker:, text: } turns in one conversational request and returns WAV
# bytes (24 kHz, mono, 16-bit). Voices picked from the Sadachbia/Orus, Algenib/Achird and Charon/Puck auditions.
module Podcast
  class GeminiSpeech
    MODEL = "gemini-3.8-flash-tts".freeze
    URL = "https://generativelanguage.googleapis.com/v1beta/interactions".freeze
    SPEAKERS = {
      "ARLIS" => { name: "Arlis", voice: "Algenib", style: "warm, cinematic and emotional, like a veteran studio host" },
      "TY" => { name: "Ty", voice: "Orus", style: "sharp, upbeat and analytical, with quick energy" }
    }.freeze
    ATTEMPTS = 3
    # Keys tried in order. A key that answers 429 (quota/rate limit) is skipped for the rest of this process, so a
    # long episode render moves to the fallback once and stays there.
    KEY_VARS = %w[GEMINI_API_KEY GEMINI_API_KEY_FALLBACK].freeze

    @exhausted_keys = []
    class << self
      attr_reader :exhausted_keys
    end

    # speakers: { "KEY" => { name:, voice:, style: } } to voice someone other than the podcast hosts (one speaker works).
    def self.call(turns, speakers: SPEAKERS)
      new(turns, speakers: speakers).call
    end

    def initialize(turns, speakers: SPEAKERS)
      @turns = turns
      @speakers = speakers
    end

    def call
      attempts = 0
      begin
        attempts += 1
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        reply = JSON.parse(post(request_body).body)
        # Before the audio check: a reply with no audio in it can still be billed.
        LlmUsage.record_gemini(MODEL, reply, seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
        audio = find_base64_audio(reply)
        raise "No audio in Gemini response" unless audio

        Base64.decode64(audio)
      rescue StandardError => error
        raise if attempts >= ATTEMPTS

        $stderr.puts "[gemini] #{error.message.lines.first&.strip} (retry #{attempts}/#{ATTEMPTS - 1})"
        sleep 3 * attempts
        retry
      end
    end

    private

    attr_reader :turns, :speakers

    def request_body
      {
        model: MODEL,
        input: [ { type: "user_input", content: turns.map { |turn| content_for(turn) } } ],
        response_format: { type: "audio" },
        generation_config: {
          # No "mode" key: Google's API started rejecting it (it was optional, and conversational is the default for
          # two speakers).
          speech_config: { speakers: configured_speakers.map { |speaker| { speaker: speaker[:name], voice: speaker[:voice] } } }
        }
      }
    end

    # The API wants 2-10 speakers configured; a one-voice read gets a stand-in that is never given a line.
    def configured_speakers
      list = speakers.values
      list.size == 1 ? list + [ { name: "Unused", voice: list.first[:voice] == "Puck" ? "Charon" : "Puck" } ] : list
    end

    def content_for(turn)
      speaker = speakers.fetch(turn[:speaker])
      { type: "text", text: turn[:text],
        annotations: [ { type: "speech_metadata", speaker: speaker[:name], style: turn[:style] || speaker[:style] } ] }
    end

    def post(body)
      keys = KEY_VARS.filter_map { |var| ENV[var].presence }
      raise KeyError, "GEMINI_API_KEY is not set" if keys.empty?

      available = keys - self.class.exhausted_keys
      available = keys if available.empty? # all hit a limit earlier: try them again (per-minute limits reset)
      response = nil
      available.each_with_index do |key, index|
        response = post_with_key(body, key)
        return response if response.is_a?(Net::HTTPSuccess)
        break unless response.code == "429"

        self.class.exhausted_keys << key unless self.class.exhausted_keys.include?(key)
        $stderr.puts "[gemini] key #{index + 1} hit its limit, switching to fallback" if available[index + 1]
      end
      raise "Gemini #{response.code}: #{response.body.to_s[0, 600]}"
    end

    def post_with_key(body, key)
      uri = URI(URL)
      request = Net::HTTP::Post.new(uri, "Content-Type" => "application/json", "x-goog-api-key" => key)
      request.body = JSON.generate(body)
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, read_timeout: 300) { |http| http.request(request) }
    end

    def find_base64_audio(node)
      case node
      when Hash then node.each_value { |value| (found = find_base64_audio(value)) && (return found) } && nil
      when Array then node.each { |value| (found = find_base64_audio(value)) && (return found) } && nil
      when String then node if node.size > 1000 && node.match?(/\A[A-Za-z0-9+\/=\s]+\z/)
      end
    end
  end
end
