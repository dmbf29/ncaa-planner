module DynastyApi
  # Turns one Dynasty API game (`/games/{key}`, with its `box_score`) into the row shapes GameStats::CommitService takes,
  # as DynastyRewired::BoxScoreMapper's Result so the sync preview and import are shared. Players are matched by their
  # player key (`Players[].Key`, saved on StudentSeason#dynasty_api_player_key by the roster import), so the
  # abbreviated names on the box score ("D.Kershaw") don't matter; a line whose key isn't on the school's roster is
  # returned in `unmatched` (empty lines are dropped) and the import is held, as with Dynasty Rewired.
  class BoxScoreMapper
    Result = DynastyRewired::BoxScoreMapper::Result

    # players_by_key: { "player_key" => StudentSeason } for the season (built once per sync).
    def initialize(api_game, season:, players_by_key:, colleges: DynastyRewired::CollegeLookup.new)
      @game = api_game
      @box = api_game["box_score"]
      @season = season
      @players_by_key = players_by_key
      @colleges = colleges
    end

    def call
      home = @colleges.find(@game.dig("home", "team"))
      away = @colleges.find(@game.dig("away", "team"))
      game = home && away && find_game(home, away)

      Result.new(game: game, college_stats: game ? college_stats(home, away) : [], player_stats: [], unmatched: [], ambiguous: []).tap do |result|
        player_rows(result, "Home" => home, "Away" => away) if game
      end
    end

    private

    def find_game(home, away)
      games = Game.joins(:week).where(weeks: { season_id: @season.id }, home_college: home, away_college: away).includes(:week).to_a
      return games.first if games.size <= 1

      number = DynastyRewired::WeekResults.game_week_number(@game["displayed_week"])
      games.find { |game| game.week.number == number }
    end

    def college_stats(home, away)
      { "Home" => home, "Away" => away }.map do |side, college|
        team = @box[side] || {}
        stats = team["Stats"] || {}
        fields = StatMap::COLLEGE.transform_values { |name| stats[name] }
        StatMap::QUARTERS.each_with_index { |column, index| fields[column] = Array(team["Quarters"])[index] }
        fields[:final_score] = team["Score"]
        { team: college.name, fields: fields }
      end
    end

    def player_rows(result, colleges)
      team_keys = { "Home" => @game.dig("home", "team_key"), "Away" => @game.dig("away", "team_key") }
      colleges.each do |side, college|
        Array(@box["Players"]).select { |player| player["Team"] == team_keys[side] }.each do |player|
          fields = StatMap::PLAYER.transform_values { |name| player.dig("Stats", name) }
          student_season = @players_by_key[player["Key"].to_s]
          student_season = nil unless student_season&.college_season&.college_id == college.id
          row = { student_season_id: student_season&.id, name: student_season&.student&.name || player["Name"],
                  position: DynastyRewired::Rosters::POSITIONS[player["Position"].to_i], team: college.name, fields: fields }

          next result.player_stats << row if student_season
          next if GameStats::StatFields.empty_line?(fields)

          result.unmatched << row
        end
      end
    end
  end
end
