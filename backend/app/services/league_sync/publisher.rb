module LeagueSync
  # Local-only: cut a game's highlights and upload them and the full game to YouTube (rake youtube:publish_pending, which
  # also posts to Discord), as its own process so it outlives whoever attached the recording. AUTO_PUBLISH=0 turns it off.
  # It gets its own process group: when the scheduled sync (launchd) attaches the recording, launchd kills whatever is
  # left in the sync's group as soon as the sync ends.
  module Publisher
    LOG = Rails.root.join("log", "youtube_publish.log")

    def self.start(game)
      return if ENV["AUTO_PUBLISH"] == "0"

      Process.detach(Process.spawn({ "RAILS_ENV" => "development", "PRIORITY_GAME" => game.id.to_s }, Rails.root.join("bin", "rails").to_s,
                                   "youtube:publish_pending", chdir: Rails.root.to_s, out: [ LOG.to_s, "a" ], err: [ LOG.to_s, "a" ], pgroup: true))
    end
  end
end
