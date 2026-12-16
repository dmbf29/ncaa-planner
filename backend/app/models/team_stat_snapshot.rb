# A team's season-to-date stats as of one week: the game's Team Stats screen, read from Dynasty API's /team-stats by
# the league sync (source "dynasty_api", every FBS team, one row per period the API has seen; the period "2029 Wk 4"
# is the game's Week 3, so the row is saved against Week 3, the stats through that week's games).
#
# Rows with source "screenshot" were copied from the old hand-uploaded team stats (2026-2028, Sun Belt only): their
# week is the one their points added up through, or blank when that couldn't be worked out.
#
# Totals only: divide by games_played for per-game numbers (a team with a bye has played fewer). Per-game and
# percentage fields from the API aren't stored, since they follow from these.
class TeamStatSnapshot < ApplicationRecord
  SOURCES = %w[dynasty_api screenshot].freeze

  # Our column => Dynasty API /team-stats `stats` key.
  API_FIELDS = {
    games_played: "GamesPlayed",
    points_scored: "OffPoints", total_offensive_yards: "OffTotalYards", yards_per_play: "OffYardsPerPlay",
    passing_yards: "OffPassYards", passing_touchdowns: "OffPassTD", rushing_yards: "OffRushYards",
    rushing_touchdowns: "OffRushTD", first_downs: "OffFirstdown", sacks_allowed: "OffSacksAllowed",
    points_allowed: "DefPointsAllowed", total_yards_allowed: "DefTotalYards", passing_yards_allowed: "DefPassYards",
    rushing_yards_allowed: "DefRushYards", defensive_sacks: "DefSacks", defensive_interceptions: "DefInterceptions",
    fumble_recoveries: "TurnoverFumblesRec",
    third_down_conversions: "ThirdDownConversions", third_down_attempts: "ThirdDownAttempts",
    fourth_down_conversions: "FourthDownConversions", fourth_down_attempts: "FourthDownAttempts",
    two_point_conversions: "TwoPointConversions", two_point_attempts: "TwoPointAttempts",
    red_zone_trips: "RedZoneOffAttend", red_zone_touchdowns: "RedZoneOffTD", red_zone_field_goals: "RedZoneOffFG",
    red_zone_trips_allowed: "RedZoneDefAttend", red_zone_touchdowns_allowed: "RedZoneDefTD",
    red_zone_field_goals_allowed: "RedZoneDefFG",
    penalties: "NumPenalties", penalty_yards: "PenaltiesYards",
    giveaways: "TurnoverGiveaways", takeaways: "TurnoverTakeaways", fumbles_lost: "TurnoverFumblesLost",
    interceptions_thrown: "TurnoverOffInt"
  }.freeze

  STAT_COLUMNS = (API_FIELDS.keys - [ :games_played ]).freeze

  belongs_to :college_season
  belongs_to :week, optional: true

  validates :source, inclusion: { in: SOURCES }
  validates :games_played, numericality: { greater_than_or_equal_to: 0 }
  validates :week_id, uniqueness: { scope: :college_season_id }, allow_nil: true

  # college_season_id => its newest snapshot (by week; a snapshot without a week only when it's the team's only one),
  # for every team in the season that has one.
  def self.latest_by_college_season(season)
    joins(:college_season).where(college_seasons: { season_id: season.id }).eager_load(:week)
      .order(Arel.sql("weeks.number DESC NULLS LAST"), id: :desc).to_a
      .group_by(&:college_season_id).transform_values(&:first)
  end

  def turnover_margin
    takeaways - giveaways if takeaways && giveaways
  end

  # A total divided by games played, or nil when either is missing.
  def per_game(column)
    value = public_send(column)
    value.to_f / games_played if value && games_played.positive?
  end
end
