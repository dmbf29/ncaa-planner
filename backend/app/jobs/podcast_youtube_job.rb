# Uploads a just-published podcast episode to YouTube (cover art over the audio). Runs after the feed is published, so a
# YouTube problem never holds up Spotify; a failed upload can be redone with `rake "podcast:youtube[KEY]"`.
class PodcastYoutubeJob < ApplicationJob
  queue_as :default

  def perform(key)
    Podcast::YoutubeEpisode.new(key).call
  rescue StandardError => e
    Rails.logger.error("YouTube upload of podcast #{key} failed: #{e.class}: #{e.message}")
  end
end
