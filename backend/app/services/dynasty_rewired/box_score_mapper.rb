module DynastyRewired
  # Turns one Dynasty Rewired box score into the same row shapes GameStats::CommitService takes
  # (college_stats / player_stats), matching each player to a roster StudentSeason by name. Players
  # that can't be matched, or match more than one roster spot, are returned in `unmatched` /
  # `ambiguous` instead of being guessed; CommitService skips any row with no student_season_id.
  class BoxScoreMapper
    Result = Struct.new(:game, :college_stats, :player_stats, :unmatched, :ambiguous, keyword_init: true)

    # week_number: the game's week, from the box score's periodId. Needed when the same two teams met twice with the
    # same home team (UL Monroe hosted Marshall in both the 2028 Sun Belt title game and the national title game).
    def initialize(box_score, season:, colleges: CollegeLookup.new, week_number: nil)
      @box = box_score
      @season = season
      @colleges = colleges
      @week_number = week_number
    end

    def call
      home = @colleges.find(@box.dig("game", "homeName"))
      away = @colleges.find(@box.dig("game", "awayName"))
      game = home && away && find_game(home, away)

      Result.new(game: game, college_stats: game ? college_stats(home, away) : [], player_stats: [], unmatched: [], ambiguous: []).tap do |result|
        player_rows(result, "home" => home, "away" => away) if game
      end
    end

    def self.normalize(name)
      name.to_s.downcase.gsub(/[^a-z ]/, "").squeeze(" ").strip
    end

    private

    def find_game(home, away)
      games = Game.joins(:week).where(weeks: { season_id: @season.id }, home_college: home, away_college: away).includes(:week).to_a
      return games.first if games.size <= 1

      games.find { |game| game.week.number == @week_number }
    end

    def college_stats(home, away)
      { "home" => home, "away" => away }.map do |side, college|
        { team: college.name, fields: StatMap::COLLEGE.transform_values { |code| @box.dig(side, code) } }
      end
    end

    def player_rows(result, colleges)
      colleges.each do |side, college|
        roster = StudentSeason.joins(:college_season).where(college_seasons: { college_id: college.id, season_id: @season.id })
                              .includes(:student).group_by { |ss| self.class.normalize(ss.student.name) }
        next if roster.empty? # an opponent we don't coach has no saved roster to match against

        team_id = @box.dig("game", "#{side}TeamId")

        @box["players"].select { |p| p["teamId"] == team_id }.each do |player|
          fields = StatMap::PLAYER.transform_values { |code| player["stats"][code] }
          matches = roster[self.class.normalize(player["name"])] || []
          row = { student_season_id: matches.first&.id, name: player["name"], position: player["position"], team: college.name, fields: fields }

          next result.player_stats << row if matches.one?
          next if GameStats::StatFields.empty_line?(fields)

          (matches.empty? ? result.unmatched : result.ambiguous) << row
        end
      end
    end
  end
end
