module Discord
  # Announces a newly published podcast episode. It first links only the Spotify show: Spotify assigns the episode's own link
  # a few minutes later, when it picks the episode up from the RSS feed, and the YouTube upload takes a minute or two. Each of
  # them refreshes the post when it's done (PodcastEpisodeLinkJob, Podcast::YoutubeEpisode), with whichever links exist by then.
  class PodcastEpisodePost
    SPOTIFY_SHOW_URL = "https://open.spotify.com/show/#{Spotify::Episodes::SHOW_ID}".freeze

    def self.message(title:, season:, episode:, episode_url: nil, youtube_id: nil)
      [ "🎙️ New episode of #{Podcast::Show::TITLE}",
        "**#{title}**",
        "Season #{season}, Episode #{episode}",
        "🎧 Listen on Spotify: #{episode_url || SPOTIFY_SHOW_URL}",
        ("▶️ Watch on YouTube: https://youtu.be/#{youtube_id}" if youtube_id.present?),
        ("-# It can take a few minutes to show up on Spotify." unless episode_url) ].compact.join("\n")
    end

    # Edits a published episode's announcement to link the episode on Spotify and YouTube, as far as each has it. Returns
    # false when the episode has no announcement. `key` as in pod/feed/episodes.json.
    def self.refresh(key, webhook: Webhook.new)
      message_id = message_id_for(key)
      entry = Podcast::Publisher.new.entry(key)
      return false unless message_id && entry && Webhook.configured?

      url = Spotify::Episodes.new.url_for(entry["title"]) if Spotify::Episodes.configured?
      webhook.edit(message_id, message(title: entry["title"], season: entry["season"], episode: entry["episode"],
                                       episode_url: url, youtube_id: entry["youtube_id"]))
      true
    end

    # The announcement's message id, from the episode folder's discord.json (GamePreviews::DiscordShare). The folder is
    # "<year>_<slug>"; the key ends in the same with dashes.
    def self.message_id_for(key)
      Dir[File.join(Podcast::Show::ROOT, "episodes", "*", GamePreviews::DiscordShare::RECORD)].each do |path|
        folder = File.basename(File.dirname(path)).tr("_", "-")
        return JSON.parse(File.read(path))["podcast_message_id"] if key == "rising-in-the-sun-belt-#{folder}"
      end
      nil
    end

    def initialize(title:, season:, episode:, webhook: Webhook.new)
      @args = { title: title, season: season, episode: episode }
      @webhook = webhook
    end

    # Posts the announcement and returns the Discord message id, or nil when no webhook is configured. `files`: images
    # to attach (the episode's Game Preview cards).
    def call(files: [])
      return unless Webhook.configured?

      @webhook.post(self.class.message(**@args), files: files)
    end

    # Replaces the show link with the episode's own link, keeping the YouTube link if it has one.
    def link_episode(message_id, episode_url, youtube_id: nil)
      @webhook.edit(message_id, self.class.message(**@args, episode_url: episode_url, youtube_id: youtube_id))
    end
  end
end
