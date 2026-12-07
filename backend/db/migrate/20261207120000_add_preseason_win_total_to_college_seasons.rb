class AddPreseasonWinTotalToCollegeSeasons < ActiveRecord::Migration[8.0]
  def change
    # The win total the Win Totals show published for this team, kept so the
    # report cards grade against that number even after ratings move.
    add_column :college_seasons, :preseason_win_total, :decimal, precision: 4, scale: 1
  end
end
