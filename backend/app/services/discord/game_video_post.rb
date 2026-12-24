module Discord
  # One Discord post per game with its highlights and full-game videos, hiding the score in a spoiler. It is posted when the
  # first video is uploaded (the other one reads "Coming soon") and edited (games.discord_message_id) when the other one arrives. Safe to call after every upload.
  #
  # The post carries the game's Game Review card (GameReviews::Card), blurred as a spoiler like the score. It's drawn again on
  # every edit, so it picks up a corrected box score or a narrative written since. A card that can't be drawn or sent
  # never holds the post up: the text goes out on its own (and an edit leaves the earlier card in place).
  class GameVideoPost
    # Games before this season and week are never posted, so uploading older replays doesn't flood the channel.
    FIRST_POSTED = [ 2028, 12 ].freeze

    LINES = { "highlights" => "🎬 Highlights", "full" => "📺 Full game" }.freeze

    def self.message(game)
      week = game.week
      videos = game.game_videos.select { |video| video.provider == "youtube" }.group_by(&:kind).transform_values(&:first)
      away = game.away_college.name
      home = game.home_college.name
      scores = game.college_game_stats.to_h { |stat| [ stat.college_id, stat.final_score ] }
      matchup = "**#{away} at #{home}**"
      matchup += " ||#{away} #{scores[game.away_college_id]}, #{home} #{scores[game.home_college_id]}||" if scores.values_at(game.away_college_id, game.home_college_id).all?

      links = LINES.map { |kind, label| "#{label_for(kind, label, videos[kind])}: #{videos[kind] ? "https://youtu.be/#{videos[kind].source}" : "Coming soon"}" }
      [ "#{week.season.year} season · #{week.name || "Week #{week.number}"}", matchup, *links ].join("\n")
    end

    # The highlights line says which cut it links: the quick cut (the Highlights Show is on its way) or the show.
    def self.label_for(kind, label, video)
      return label unless video
      return "🎙️ Highlights Show" if Highlights::ShowPublisher.show?(video)
      return "🎬 Highlights (quick cut; the Highlights Show is on its way)" if Highlights::ShowPublisher.quick_cut?(video)

      label
    end

    def initialize(game, webhook: Webhook.new)
      @game = game
      @webhook = webhook
    end

    # Posts, or edits the earlier post. Returns false if skipped (no webhook, or no YouTube video yet).
    def call
      return false unless Webhook.configured? && ready?

      Dir.mktmpdir("game_review") { |dir| send_post(self.class.message(@game), review_card(dir)) }
      true
    end

    def ready?
      return false if ([ @game.week.season.year, @game.week.number ] <=> FIRST_POSTED).negative?

      @game.game_videos.any? { |video| video.provider == "youtube" }
    end

    private

    def send_post(content, files)
      if @game.discord_message_id
        begin
          with_or_without(files) { |attached| @webhook.edit(@game.discord_message_id, content, files: attached) }
          return
        rescue Webhook::NotFound
          # The post was deleted in Discord; fall through and post it again.
        end
      end
      @game.update_columns(discord_message_id: with_or_without(files) { |attached| @webhook.post(content, files: attached) })
    end

    # Discord refusing the image (too large, say) shouldn't cost the post: it's sent again as text only.
    def with_or_without(files)
      yield files
    rescue Webhook::NotFound
      raise
    rescue Webhook::Error => e
      raise if files.empty?

      Rails.logger.warn("Game Review card for game #{@game.id} wasn't accepted: #{e.message}")
      yield []
    end

    # [path of the card], or [] when the game has no box score or the card can't be drawn here (no Chrome on a server).
    def review_card(dir)
      return [] unless GameReviews::Report.possible?(@game)

      [ GameReviews::Card.draw(@game, dir: dir) ]
    rescue StandardError => e
      Rails.logger.warn("Game Review card for game #{@game.id} failed: #{e.class}: #{e.message}")
      []
    end
  end
end
