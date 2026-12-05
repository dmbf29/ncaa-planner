module Scheduling
  # The scheduling rules that depend only on a season's setup. Bookings across coaches (no repeat before another
  # coach's week) join this when coaches start choosing their own opponents.
  module Rules
    WEEK_NUMBERS = (0..13).freeze
    # Every team plays 12 regular-season games in weeks 0-13; whichever open weeks a coach leaves empty are their byes
    # (teams' schedules differ too much for a league-wide bye week).
    GAMES_PER_SEASON = 12

    # At least one non-conference road game; the reigning national champion needs two. Pass `champion_id` (from
    # last_champion_id) when checking several teams, so the title game is only looked up once.
    def self.road_games_required(college_season, champion_id: last_champion_id(college_season.season))
      champion_id == college_season.college_id ? 2 : 1
    end

    # The college that won the previous season's national championship game, if it's been played.
    def self.last_champion_id(season)
      previous = season.previous_season
      return unless previous

      final = Game.joins(:week).where(weeks: { season_id: previous.id }, cfp_round: :championship).includes(:college_game_stats).first
      return unless final&.played?

      final.college_game_stats.max_by(&:final_score)&.college_id
    end
  end
end
