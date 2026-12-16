module DynastyApi
  # DynastyRewired::SigningDayDetails (transfers in and high school signees' overalls, read from NEXT season's rosters)
  # with Dynasty API's rosters: a player keeps his player_key from season to season, so one on a coached team's
  # next-season roster whose key was on a different school this season transferred in. The rosters are reshaped into the
  # fields the parent reads (playerId, positionCode, firstName, lastName, overall, nilCompensation), so its matching and
  # #commit are shared.
  class SigningDayDetails < DynastyRewired::SigningDayDetails
    # portal_rows: DynastyApi::TransferPortal#matched, for the transfers' stars and portal ranks.
    def initialize(portal_rows, season:, client: Client.new, colleges: DynastyRewired::CollegeLookup.new)
      super(nil, season: season, client: client, colleges: colleges)
      @portal_rows = Array(portal_rows)
    end

    def call
      players = next_season_players
      return unavailable("Dynasty API has no #{next_year} rosters yet; they appear once the game reaches the next season.") if players.empty?

      result = Result.new(year: next_year, stage: "#{next_year} rosters", transfers: [], overalls: [], unmatched_signees: [], already_rated: 0)
      by_team = players.group_by { |player| player["teamKey"] }
      coached_college_seasons.each do |college_season|
        team_key = team_keys[college_season.college_id] or next
        roster = by_team[team_key] || []
        add_transfers(result, college_season, roster)
        add_overalls(result, college_season, roster.reject { |player| this_season_players.key?(player["playerId"]) })
      end
      result
    rescue Client::Error => e
      unavailable(e.message)
    end

    private

    def next_season_players
      @next_season_players ||= @client.rosters(next_year).map do |player|
        { "playerId" => player["player_key"].to_s, "teamKey" => player["team_key"],
          "positionCode" => DynastyRewired::Rosters::POSITIONS.index(player["position"]),
          "firstName" => player["first_name"], "lastName" => player["last_name"], "overall" => player["overall"],
          "nilCompensation" => player["nil_compensation"] }
      end
    rescue Client::NotFound
      []
    end

    # college id => Dynasty API team key, from the standings' school names.
    def team_keys
      @team_keys ||= @client.standings["data"].filter_map { |team| (college = @colleges.find(team["name"])) && [ college.id, team["team_key"] ] }.to_h
    end

    # dynasty_api_player_key => this season's StudentSeason, league-wide.
    def this_season_players
      @this_season_players ||= StudentSeason.joins(:college_season)
                                            .where(college_seasons: { season_id: @season.id })
                                            .where.not(dynasty_api_player_key: nil)
                                            .includes(:student, college_season: :college)
                                            .index_by(&:dynasty_api_player_key)
    end

    # player_key => the portal entry's stars and ranks, for the transfers matched to a roster player.
    def portal_entries
      @portal_entries ||= @portal_rows.to_h { |row| [ row[:student_season].dynasty_api_player_key.to_s, row[:entry] ] }
    end
  end
end
