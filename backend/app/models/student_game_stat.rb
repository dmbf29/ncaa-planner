class StudentGameStat < ApplicationRecord
  belongs_to :game
  belongs_to :student_season

  validates :student_season_id, uniqueness: { scope: :game_id }

  # A rough "who had the biggest day" score, for picking a game's standouts: a touchdown is worth about 60 yards, a
  # turnover given up costs about 30-45.
  def performance_score
    n = ->(value) { value.to_f }
    n.(passing_yards) / 25 + n.(passing_tds) * 4 - n.(passing_interceptions) * 3 +
      n.(rushing_yards) / 10 + n.(rushing_tds) * 6 - n.(rushing_fumbles) * 3 +
      n.(receiving_yards) / 10 + n.(receiving_tds) * 6 +
      n.(defense_tackles) * 0.5 + n.(defense_tfl) + n.(defense_sacks) * 4 +
      n.(defense_interceptions) * 5 + n.(defense_forced_fumbles) * 3 + n.(defense_touchdowns) * 6
  end
end
