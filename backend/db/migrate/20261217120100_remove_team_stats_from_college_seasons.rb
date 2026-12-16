# The screenshot team stats now live in team_stat_snapshots (copied by the previous migration).
class RemoveTeamStatsFromCollegeSeasons < ActiveRecord::Migration[8.0]
  def change
    change_table :college_seasons, bulk: true do |t|
      t.remove :points_scored, :total_offensive_yards, :passing_yards, :passing_touchdowns, :rushing_yards,
               :rushing_touchdowns, :first_downs, :points_allowed, :total_yards_allowed, :passing_yards_allowed,
               :rushing_yards_allowed, :defensive_sacks, :fumble_recoveries, :defensive_interceptions, type: :integer
      t.remove :yards_per_play, type: :float
    end
  end
end
