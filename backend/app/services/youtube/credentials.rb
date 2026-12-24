require "googleauth"

module Youtube
  # OAuth plumbing for the one YouTube channel games are uploaded to. The client id and secret
  # come from a Google Cloud "Desktop app" OAuth client; the refresh token is issued once by
  # `rake youtube:authorize` and lets the uploader get fresh access tokens without signing in.
  module Credentials
    # Full channel access (upload + editing titles/descriptions of videos the app uploaded); a refresh token issued
    # with only youtube.upload can't rename videos, so re-run `rake youtube:authorize` after widening this.
    SCOPE = "https://www.googleapis.com/auth/youtube".freeze
    AUTH_URI = "https://accounts.google.com/o/oauth2/v2/auth".freeze
    TOKEN_URI = "https://oauth2.googleapis.com/token".freeze
    # "Rising from the Sun Belt", the only channel anything should be uploaded to. Google's sign-in also offers the
    # owner's personal channel, and a token for that one uploads there without any error.
    CHANNEL_ID = "UCF7l0MrkFRNeEwwgGp__dcA".freeze

    module_function

    def client(redirect_uri: nil, refresh_token: nil)
      Signet::OAuth2::Client.new(
        authorization_uri: AUTH_URI,
        token_credential_uri: TOKEN_URI,
        client_id: ENV.fetch("YOUTUBE_CLIENT_ID"),
        client_secret: ENV.fetch("YOUTUBE_CLIENT_SECRET"),
        scope: SCOPE,
        redirect_uri: redirect_uri,
        refresh_token: refresh_token
      )
    end

    # A client that can already upload; raises KeyError naming the missing env var.
    def authorized_client
      client(refresh_token: refresh_token).tap(&:fetch_access_token!)
    end

    # Read from backend/.env on every call, not the copy loaded at boot: a long-running server kept the old token after
    # `rake youtube:authorize` replaced it, and uploaded a podcast episode to the wrong channel. ENV where there's no .env.
    def refresh_token
      file = Rails.root.join(".env")
      (file.exist? && Dotenv.parse(file.to_s)["YOUTUBE_REFRESH_TOKEN"].presence) || ENV.fetch("YOUTUBE_REFRESH_TOKEN")
    end

    # Replaces the YOUTUBE_REFRESH_TOKEN line in backend/.env (or adds one), leaving every other line as it was.
    def save_refresh_token(token, file: Rails.root.join(".env"))
      line = "YOUTUBE_REFRESH_TOKEN=#{token}"
      text = File.exist?(file) ? File.read(file) : ""
      pattern = /^(?:export )?YOUTUBE_REFRESH_TOKEN=.*$/
      text = if text.match?(pattern)
        text.gsub(pattern) { line }
      else
        "#{text}#{"\n" unless text.empty? || text.end_with?("\n")}#{line}\n"
      end
      File.write(file, text)
    end
  end
end
