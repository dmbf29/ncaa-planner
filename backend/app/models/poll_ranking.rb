# One team's spot in one of the week's polls ("media", "coaches" or "playoff"), as Dynasty Rewired captured it. See
# CollegeWeekRanking for the single Top 25 the rest of the app reads.
class PollRanking < ApplicationRecord
  POLLS = %w[media coaches playoff].freeze

  belongs_to :week
  belongs_to :college

  validates :poll, inclusion: { in: POLLS }
  validates :ranking, presence: true, uniqueness: { scope: [ :week_id, :poll ] }
  validates :college, uniqueness: { scope: [ :week_id, :poll ] }
end
