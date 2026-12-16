# Puts an episode's Game Preview cards (GamePreviews::Run) on Discord. Publishing attaches them to the episode's
# announcement (Podcast::EpisodeRun#announce); sharing from the Export page afterwards replaces the attachments on
# the same message(s), so re-drawn cards never post twice. With no announcement on record (an episode published before
# this existed, or with Discord off at the time) the cards get a message of their own, and later shares edit that one.
#
# Which messages carry the cards is kept in the episode folder's discord.json:
#   podcast_message_id   the announcement, when publishing posted one
#   card_message_ids     the messages the cards are attached to, 10 per message (Discord's limit), first one first
module GamePreviews
  class DiscordShare
    RECORD = "discord.json"

    def self.record(spec)
      path = File.join(spec.dir, RECORD)
      File.exist?(path) ? JSON.parse(File.read(path)) : {}
    end

    def self.remember(spec, **attributes)
      FileUtils.mkdir_p(spec.dir)
      File.write(File.join(spec.dir, RECORD), JSON.pretty_generate(record(spec).merge(attributes.stringify_keys)))
    end

    def initialize(spec:, webhook: Discord::Webhook.new)
      @spec = spec
      @webhook = webhook
    end

    # Returns the ids of the messages the cards are on.
    def call
      raise Discord::Webhook::Error, "DISCORD_WEBHOOK_URL is not set." unless Discord::Webhook.configured?

      paths = Run.paths(@spec)
      raise "Make the game previews first." if paths.empty?

      record = self.class.record(@spec)
      targets = Array(record["card_message_ids"]).presence || Array(record["podcast_message_id"])
      ids = paths.each_slice(Discord::Webhook::MAX_FILES).with_index.map do |files, index|
        attach(targets[index], files) || @webhook.post(index.zero? ? headline : "🏈 More game previews", files: files)
      end
      # Fewer cards than last time: a follow-up message left over loses its now-stale cards.
      targets.drop(ids.size).each do |message_id|
        @webhook.replace_attachments(message_id, [])
      rescue Discord::Webhook::NotFound
        next
      end
      self.class.remember(@spec, card_message_ids: ids)
      ids
    end

    private

    # The existing message's id once its attachments are replaced, or nil when there's none (or it was deleted).
    def attach(message_id, files)
      return nil unless message_id

      @webhook.replace_attachments(message_id, files)
      message_id
    rescue Discord::Webhook::NotFound
      nil
    end

    def headline
      titles = Run.list(@spec).map { |entry| "• #{entry['title']}" }
      [ "🏈 **Game Previews: #{@spec.preview_label.presence || "Week #{@spec.preview_week}"}**", *titles ].join("\n")
    end
  end
end
