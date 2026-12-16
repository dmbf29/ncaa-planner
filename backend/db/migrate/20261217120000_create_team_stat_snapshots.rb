# Season-to-date team stats, one row per team per week, from Dynasty API's /team-stats (the game's Team Stats screen).
# Replaces the 15 screenshot columns on college_seasons, which held one overwritten copy for the Sun Belt only; those
# are copied in here as source "screenshot" (see #copy_screenshots) and dropped in the next migration.
class CreateTeamStatSnapshots < ActiveRecord::Migration[8.0]
  STAT_COLUMNS = %i[
    points_scored total_offensive_yards passing_yards passing_touchdowns rushing_yards rushing_touchdowns first_downs
    sacks_allowed
    points_allowed total_yards_allowed passing_yards_allowed rushing_yards_allowed defensive_sacks
    defensive_interceptions fumble_recoveries
    third_down_conversions third_down_attempts fourth_down_conversions fourth_down_attempts
    two_point_conversions two_point_attempts
    red_zone_trips red_zone_touchdowns red_zone_field_goals
    red_zone_trips_allowed red_zone_touchdowns_allowed red_zone_field_goals_allowed
    penalties penalty_yards giveaways takeaways fumbles_lost interceptions_thrown
  ].freeze

  SCREENSHOT_COLUMNS = %i[
    points_scored total_offensive_yards yards_per_play passing_yards passing_touchdowns rushing_yards rushing_touchdowns
    first_downs points_allowed total_yards_allowed passing_yards_allowed rushing_yards_allowed defensive_sacks
    fumble_recoveries defensive_interceptions
  ].freeze

  class MigrationCollegeSeason < ActiveRecord::Base
    self.table_name = "college_seasons"
  end

  class MigrationSnapshot < ActiveRecord::Base
    self.table_name = "team_stat_snapshots"
  end

  def up
    create_table :team_stat_snapshots do |t|
      t.references :college_season, null: false, foreign_key: true
      t.references :week, foreign_key: true
      t.string :source, null: false
      t.integer :dynasty_api_period_id
      t.integer :games_played, null: false
      t.float :yards_per_play
      STAT_COLUMNS.each { |column| t.integer column }
      t.timestamps
    end
    add_index :team_stat_snapshots, %i[college_season_id week_id], unique: true

    copy_screenshots
  end

  def down
    drop_table :team_stat_snapshots
  end

  private

  # The week each screenshot ran through is worked out from points: the first run of the team's played games (by week)
  # whose scores add up to the saved points. When none does, the week is left blank and games played is its record.
  def copy_screenshots
    MigrationCollegeSeason.where.not(points_scored: nil).find_each do |cs|
      games = select_rows(<<~SQL.squish)
        SELECT weeks.id, own.final_score
        FROM games
        JOIN weeks ON weeks.id = games.week_id
        JOIN college_game_stats own ON own.game_id = games.id AND own.college_id = #{cs.college_id.to_i}
        JOIN college_game_stats opp ON opp.game_id = games.id AND opp.college_id <> #{cs.college_id.to_i}
        WHERE weeks.season_id = #{cs.season_id.to_i} AND own.final_score IS NOT NULL AND opp.final_score IS NOT NULL
        ORDER BY weeks.number
      SQL
      running = 0
      index = games.index { |_, score| (running += score.to_i) == cs.points_scored }

      MigrationSnapshot.create!(
        college_season_id: cs.id, week_id: index && games[index][0], source: "screenshot",
        games_played: index ? index + 1 : cs.wins.to_i + cs.losses.to_i,
        **SCREENSHOT_COLUMNS.index_with { |column| cs[column] }
      )
    end
  end
end
