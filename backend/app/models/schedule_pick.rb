# A coach's chosen opponent for one open week. Becomes a real Game when the coach confirms (Scheduling::PickRules#confirm!).
class SchedulePick < ApplicationRecord
  belongs_to :college_season
  belongs_to :week
  belongs_to :opponent_college, class_name: "College"

  validates :week_id, uniqueness: { scope: :college_season_id }
end
