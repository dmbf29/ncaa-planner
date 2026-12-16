class Week < ApplicationRecord
  # The postseason weeks Season#create_weeks makes. The first two are full of bowls, so they keep the game's
  # "Bowl Week N"; the last two hold only CFP games, so they're named for them. The game (and Dynasty Rewired)
  # still label all four "Bowl Week N": BOWL_WEEK_OFFSET + N is the week number either way.
  POSTSEASON_NAMES = {
    16 => "Bowl Week 1", 17 => "Bowl Week 2", 18 => "CFP Semifinals", 19 => "National Championship"
  }.freeze
  BOWL_WEEK_OFFSET = 15
  # The first postseason week with no bowls besides CFP games.
  FIRST_CFP_ONLY_WEEK = 18

  belongs_to :season
  has_many :games, dependent: :destroy
  has_many :college_week_rankings, dependent: :destroy
  has_many :poll_rankings, dependent: :destroy
  has_many :heisman_candidates, dependent: :destroy
  has_many :team_stat_snapshots, dependent: :destroy
  has_many :players_of_the_week, class_name: "PlayerOfTheWeek", dependent: :destroy
  has_many :bowl_projections, dependent: :destroy
  has_many :signed_recruits, dependent: :destroy

  validates :number, presence: true, uniqueness: { scope: :season }
end
