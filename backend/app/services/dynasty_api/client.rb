require "net/http"
require "digest"

module DynastyApi
  # Read-only client for Dynasty API (dynasty.prestonchoate.dev), the league sync's source since December 2026; the
  # docs are tools/api/preston_dynasty_api_docs.json. The key (`PRESTON_DYNASTY_API` in backend/.env) names the
  # dynasty, so no league id is passed. Data is as fresh as Dynasty API's own last sync of the league (every 10
  # minutes on League Pro), and only covers what it has read since the league was added (2029 Week 4): no earlier
  # periods, polls or seasons.
  #
  # Every response carries a weak ETag built from the league's data version. Each body is kept on disk with its ETag
  # (tmp/cache/dynasty_api) and asked for again with If-None-Match, so an unchanged league costs a 304 and no download;
  # that matters for the full roster list, which is about 24 MB. Limit: 120 requests a minute per key.
  class Client
    class Error < StandardError; end

    BASE = "https://dynasty.prestonchoate.dev/v1".freeze
    CACHE_DIR = Rails.root.join("tmp/cache/dynasty_api")
    MAX_RATE_LIMIT_RETRIES = 3

    def initialize(key: ENV["PRESTON_DYNASTY_API"])
      raise Error, "PRESTON_DYNASTY_API (the Dynasty API key) isn't set in backend/.env." if key.blank?

      @key = key
      @memo = {}
    end

    # { "league_id", "name", "season_text", "calendar_year", "current_period" => { "id", "season", "season_text" }, ... }
    def league
      get("league")["data"]
    end

    def league_id
      league["league_id"]
    end

    # Every game of a season (all weeks, played or not): [{ "key", "week", "displayed_week", "home", "away", "played",
    # "kind", "has_box_score", ... }]. `week` is 1-based ("Week 0" is week 1); `displayed_week` is the game's label.
    def schedule(season)
      for_season(get("schedule", season: season), season)
    end

    # One game with its `box_score` (CPU-vs-CPU games too, on League Pro).
    def game(key, season)
      get("games/#{key}", season: season)["data"]
    end

    # The period-based endpoints return the whole body: { "period" => { "id", "season", "season_text" }, "data" => [...] }.
    # period: a period id or "current"; nil is the newest period with data for that endpoint.
    def standings(period: nil) = get("standings", period: period)
    def team_stats(period: nil) = get("team-stats", period: period)
    def members(period: nil) = get("members", period: period)
    def player_stats(period: nil) = get("player-stats", period: period)
    def heisman(period: nil) = get("awards/heisman", period: period)
    def award_watch(tab: "watch", period: nil) = get("awards/watch", tab: tab, period: period)
    def periods = get("periods")["data"]

    # Recruits (`type`: recruits, transfers or overall) and the recruiting Top Classes.
    def recruits(type: "recruits", period: nil) = get("recruits", type: type, period: period)
    def recruit_classes(type: "overall", period: nil) = get("recruits/classes", type: type, period: period)

    # The recruiting pitch's school grades, every school (the game only shows a dozen around yours). Each is
    # { "period", "data" => [...] }: /school-grades is [{ "grade", "changes", "rows" => [{ "name", "letter", ... }] }]
    # (Conference Prestige rows are conferences); pro-potential is [{ "position_group", "rows" }]; playing-style is
    # [{ "stat", "archetypes" => ["WR - Speedster", ...], "rows" }]. Rows are best first.
    def school_grades(period: nil) = get("school-grades", period: period)
    def pro_potential_grades(period: nil) = get("school-grades/pro-potential", period: period)
    def playing_style_grades(period: nil) = get("school-grades/playing-style", period: period)

    # Commitment changes seen between syncs; [] before the league's first one.
    def recruit_commits(season: nil, type: "recruits")
      get("recruits/commits", season: season, type: type)["data"]
    rescue NotFound
      []
    end

    # Players of the week for a season: [{ "week", "award", "conference", "player_key", "name", "team_name", ... }].
    def weekly_awards(season)
      get("awards", season: season)["data"]
    end

    def all_americans(season)
      get("awards/all-american", season: season)["data"]
    end

    # League History: championship games and every annual award's winner, all years.
    def history(since: nil)
      get("history", since: since)["data"]
    end

    # Every FBS team's roster for a season (scope=all needs a paid plan): [{ "player_key", "team_key", "first_name",
    # "last_name", "position", "class_year", "redshirted", "ratings", "dev_trait", "injured", "injury", ... }].
    def rosters(season)
      for_season(get("rosters", season: season, scope: "all"), season)
    end

    class NotFound < Error; end

    private

    # A body's data, or [] when it's for another season: an endpoint given a season it hasn't cached may answer with
    # its newest one instead.
    def for_season(body, season)
      body["season"].nil? || body["season"].to_i == season.to_i ? body["data"] : []
    end

    def get(path, params = {}, attempt = 0)
      params = params.compact
      uri = URI("#{BASE}/#{path}")
      uri.query = URI.encode_www_form(params) if params.any?
      @memo[uri.to_s] ||= fetch(uri, attempt)
    end

    def fetch(uri, attempt)
      body_file, etag_file = cache_files(uri)
      request = Net::HTTP::Get.new(uri, "Authorization" => "Bearer #{@key}", "User-Agent" => "ncaa-planner", "Accept" => "application/json")
      request["If-None-Match"] = File.read(etag_file) if File.exist?(etag_file) && File.exist?(body_file)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: 120) { |http| http.request(request) }

      case response.code.to_i
      when 200
        FileUtils.mkdir_p(CACHE_DIR)
        File.binwrite(body_file, response.body)
        response["ETag"].present? ? File.write(etag_file, response["ETag"]) : FileUtils.rm_f(etag_file)
        JSON.parse(response.body)
      when 304 then JSON.parse(File.binread(body_file))
      when 404 then raise NotFound, "Dynasty API has nothing at #{uri.path} yet: #{error_message(response)}"
      when 429
        raise Error, "Dynasty API rate limit hit; try again in a minute." if attempt >= MAX_RATE_LIMIT_RETRIES

        sleep([ response["Retry-After"].to_i, 1 ].max.clamp(1, 30))
        fetch(uri, attempt + 1)
      else
        raise Error, "Dynasty API returned #{response.code}: #{error_message(response)}"
      end
    rescue SocketError, Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED => e
      raise Error, "Couldn't reach Dynasty API: #{e.message}"
    end

    # The key is part of the cache key, so a different dynasty's key never reads another's bodies.
    def cache_files(uri)
      name = Digest::SHA256.hexdigest("#{@key}|#{uri}")
      [ CACHE_DIR.join("#{name}.json"), CACHE_DIR.join("#{name}.etag") ]
    end

    def error_message(response)
      body = JSON.parse(response.body)
      body.dig("error", "message") || body["error"] || body["message"] || response.message
    rescue JSON::ParserError, TypeError
      response.message
    end
  end
end
