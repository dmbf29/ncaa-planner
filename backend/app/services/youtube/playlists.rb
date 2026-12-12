require "google/apis/youtube_v3"

module Youtube
  # The channel's yearly playlists ("2029 Podcasts", "2029 Full Games", "2029 Highlights"), made the first time a
  # video needs one. Playlists are public; a video's own privacy still decides who can watch it.
  class Playlists
    KINDS = { "podcast" => "Podcasts", "full" => "Full Games", "highlights" => "Highlights" }.freeze

    def self.title_for(year, kind) = "#{year} #{KINDS.fetch(kind)}"

    def initialize(service)
      @service = service
    end

    # Adds the video to its year's playlist for `kind` unless it is already there. Costs 50 quota units per add
    # (plus 50 the first time a playlist is made), against 1600 for the upload itself.
    def add(video_id, year:, kind:)
      playlist_id = find_or_create(self.class.title_for(year, kind))
      return playlist_id if video_ids(playlist_id).include?(video_id)

      insert_item(playlist_id, video_id)
      video_ids(playlist_id) << video_id
      playlist_id
    end

    private

    # Even after it reads fine, a new playlist has once refused an add, so that one error is retried a couple of times.
    def insert_item(playlist_id, video_id, attempts: 3)
      @service.insert_playlist_item("snippet", Google::Apis::YoutubeV3::PlaylistItem.new(
        snippet: Google::Apis::YoutubeV3::PlaylistItemSnippet.new(
          playlist_id: playlist_id, resource_id: Google::Apis::YoutubeV3::ResourceId.new(kind: "youtube#video", video_id: video_id)
        )
      ))
    rescue Google::Apis::ClientError => e
      raise unless e.message.include?("playlistNotFound") && (attempts -= 1).positive?

      sleep 20
      retry
    end

    def find_or_create(title)
      existing[title] ||= begin
        id = @service.insert_playlist("snippet,status", Google::Apis::YoutubeV3::Playlist.new(
          snippet: Google::Apis::YoutubeV3::PlaylistSnippet.new(title: title),
          status: Google::Apis::YoutubeV3::PlaylistStatus.new(privacy_status: "public")
        )).id
        wait_until_ready(id)
        id
      end
    end

    # A just-made playlist answers "playlistNotFound" for a minute or more. Adding to it would fail at 50 quota units a
    # try, so it is polled with a 1-unit read until it answers (up to 5 minutes).
    def wait_until_ready(playlist_id, tries: 30)
      @service.list_playlist_items("id", playlist_id: playlist_id, max_results: 1)
    rescue Google::Apis::ClientError => e
      raise unless e.message.include?("playlistNotFound") && (tries -= 1).positive?

      sleep 10
      retry
    end

    # The channel's playlists by title, read once.
    def existing
      @existing ||= paged { |token| @service.list_playlists("snippet", mine: true, max_results: 50, page_token: token) }
                      .to_h { |playlist| [ playlist.snippet.title, playlist.id ] }
    end

    def video_ids(playlist_id)
      (@video_ids ||= {})[playlist_id] ||= paged { |token|
        @service.list_playlist_items("contentDetails", playlist_id: playlist_id, max_results: 50, page_token: token)
      }.map { |item| item.content_details.video_id }
    end

    def paged
      items = []
      token = nil
      loop do
        response = yield(token)
        items.concat(response.items || [])
        token = response.next_page_token or break
      end
      items
    end
  end
end
