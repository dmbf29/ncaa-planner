module DynastyApi
  # Each league member's advance status from /members (the game's League Members screen), keyed by the
  # college_season they coach this season: ready to advance, autopilot, this week's result, recruiting hours left and
  # whether they're online. Only the league's newest period is read, and only for the season it belongs to; an older
  # season gets nothing, since the screen only describes the week being played now. Data is as fresh as Dynasty API's
  # last sync of the league (`captured_at`, about every 10 minutes).
  #
  # `game_result` is "---" until the member's game is played ("W 34-7" after); `opponent` is "Bye" on a bye week. So a
  # member who isn't ready and has a result or a bye has nothing left but to ready up. Results come winner's score first
  # ("L 17-10"); they're turned around to the team's score first, as the rest of the app shows them ("L 10-17").
  class Members
    NOT_PLAYED = "---".freeze
    BYE = "Bye".freeze

    def initialize(season, client: Client.new)
      @season = season
      @client = client
    end

    def call
      body = @client.members
      period = body["period"] || {}
      return { period: nil, members: {} } unless period["season"].to_i == @season.year

      teams = @season.college_seasons.where.not(coach_id: nil).includes(:college).to_a
      colleges = DynastyRewired::CollegeLookup.new
      members = Array(body["data"]).each_with_object({}) do |member, by_team|
        college = colleges.find(member["team_name"]) or next
        college_season = teams.find { |team| team.college_id == college.id } or next
        by_team[college_season.id] = shape(member)
      end

      { period: { label: Datasets.new(@client, @season).period_label(period) || period["season_text"],
                  captured_at: period["last_seen_at"] },
        members: members }
    end

    private

    def team_first(result)
      outcome, *scores = result.match(/\A([WLT])\s+(\d+)-(\d+)\z/)&.captures
      return result unless outcome

      low, high = scores.map(&:to_i).minmax
      outcome == "L" ? "L #{low}-#{high}" : "#{outcome} #{high}-#{low}"
    end

    def shape(member)
      played = member["game_result"].present? && member["game_result"] != NOT_PLAYED
      bye = member["opponent"] == BYE
      { gamertag: member["user_name"], role: member["role"], online: member["online"],
        ready: member["ready_to_advance"], auto_pilot: (member["auto_pilot"] unless member["auto_pilot"].blank? || member["auto_pilot"] == "Off"),
        game_result: (team_first(member["game_result"]) if played), opponent: member["opponent"], bye: bye,
        game_done: played || bye, recruiting_hours: member["recruiting_hours"], captured_at: member["captured_at"] }
    end
  end
end
