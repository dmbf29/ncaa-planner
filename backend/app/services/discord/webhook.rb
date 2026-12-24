require "net/http"

module Discord
  # Posts to, and edits messages in, the channel behind DISCORD_WEBHOOK_URL. Messages are sent with links not unfurled
  # (attached images still show: they're attachments, not embeds).
  class Webhook
    Error = Class.new(StandardError)
    NotFound = Class.new(Error)

    SUPPRESS_EMBEDS = 1 << 2
    MAX_FILES = 10 # Discord's limit of attachments on one message

    def self.configured?
      ENV["DISCORD_WEBHOOK_URL"].present?
    end

    def initialize(url = ENV["DISCORD_WEBHOOK_URL"])
      @url = url
    end

    # Returns the id of the new message. `files` are local paths to attach (at most MAX_FILES).
    def post(content, files: [])
      raise Error, "DISCORD_WEBHOOK_URL is not set." if @url.blank?

      uri = URI(@url)
      uri.query = "wait=true"
      JSON.parse(send_request(Net::HTTP::Post, uri, payload(content), files).body).fetch("id")
    end

    # Changes the text. The message keeps its attachments, unless `files` are given to replace them.
    def edit(message_id, content, files: [])
      raise Error, "DISCORD_WEBHOOK_URL is not set." if @url.blank?

      send_request(Net::HTTP::Patch, URI("#{@url}/messages/#{message_id}"), payload(content), files)
    end

    # Replaces the message's attachments with `files` (none removes them), keeping its text.
    def replace_attachments(message_id, files)
      raise Error, "DISCORD_WEBHOOK_URL is not set." if @url.blank?

      send_request(Net::HTTP::Patch, URI("#{@url}/messages/#{message_id}"), (files.empty? ? { attachments: [] } : {}), files)
    end

    private

    def payload(content)
      { content: content, flags: SUPPRESS_EMBEDS, allowed_mentions: { parse: [] } }
    end

    def send_request(verb, uri, body, files = [])
      raise Error, "Discord allows at most #{MAX_FILES} attachments on a message" if files.size > MAX_FILES

      request = verb.new(uri)
      if files.empty?
        request["Content-Type"] = "application/json"
        request.body = body.to_json
      else
        attachments = files.each_with_index.map { |path, index| { id: index, filename: File.basename(path) } }
        form = [ [ "payload_json", body.merge(attachments: attachments).to_json.b ] ] # binary, like the files, so the multipart body is one encoding
        files.each_with_index do |path, index|
          form << [ "files[#{index}]", File.binread(path), { filename: File.basename(path), content_type: content_type(path) } ]
        end
        request.set_form(form, "multipart/form-data")
      end
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", read_timeout: 120) { |http| http.request(request) }
      raise NotFound, "Discord message not found" if response.code == "404"
      raise Error, "Discord returned #{response.code}: #{response.body.to_s.truncate(200)}" unless response.is_a?(Net::HTTPSuccess)

      response
    end

    def content_type(path)
      File.extname(path).casecmp?(".png") ? "image/png" : "image/jpeg"
    end
  end
end
