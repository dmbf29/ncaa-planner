module WinTotals
  # Keeps the win total the Win Totals show published for each coached team
  # (CollegeSeason#preseason_win_total), so the report cards grade against the
  # number the hosts actually said. Rebuilding it later from current ratings
  # drifts: rosters and ratings keep changing after the show airs.
  #
  # Saved each time the show is generated while the season is still unplayed,
  # so regenerating after a roster fix replaces the line; once any game has a
  # final score the preseason is over and the saved lines are left alone.
  class PublishedLines
    # `pairs` is [[college_season, line_or_nil], ...].
    def self.save(season, pairs)
      return if season_started?(season)

      pairs.each do |college_season, line|
        next if line.nil? || college_season.preseason_win_total&.to_f == line.to_f

        # update_columns: a saved line isn't an edit to the team, so leave updated_at (and anything cached on it) alone.
        college_season.update_columns(preseason_win_total: line)
      end
    end

    def self.season_started?(season)
      CollegeGameStat.joins(game: :week).where(weeks: { season_id: season.id }).where.not(final_score: nil).exists?
    end
  end
end
