module GameStats
  # A committed game's stats rebuilt in the shape an extraction produces (one player row per category), so the
  # review form and NarrativeSynthesizer can read saved games the same way as fresh ones.
  class SavedStats
    def initialize(game)
      @game = game
    end

    def college_stats
      @game.college_game_stats.includes(:college).map do |stat|
        { team: stat.college.name, fields: stat.attributes.slice(*StatFields::COLLEGE_FIELDS.map(&:to_s)).symbolize_keys }
      end
    end

    # A StudentGameStat holds every category's columns on one row (a rushing QB has both passing_* and
    # rushing_* filled in), but the review form expects one row per category, so split back out, skipping
    # categories this player has no values in.
    def player_stats
      @game.student_game_stats.includes(student_season: [ :student, { college_season: :college } ]).flat_map do |stat|
        StatFields::CATEGORIES.filter_map { |category| category_row(stat, category) }
      end
    end

    private

    def category_row(stat, category)
      columns = StatFields::PLAYER_FIELDS.select { |field| field.to_s.start_with?("#{category}_") }
      fields = columns.index_with { |column| stat.public_send(column) }
      return nil if StatFields.empty_line?(fields)

      student_season = stat.student_season
      {
        student_season_id: stat.student_season_id,
        display_name: student_season.student.name,
        team: student_season.college_season.college.name,
        category: category,
        fields: fields
      }
    end
  end
end
