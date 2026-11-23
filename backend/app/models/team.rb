class Team < ApplicationRecord
  belongs_to :user
  belongs_to :college, optional: true
  # Linked to a dynasty, the team follows `college` in that dynasty: its roster and signed recruits can be pulled
  # in from there (TeamDynastySync).
  belongs_to :dynasty, optional: true

  has_many :squads, dependent: :destroy
  has_many :position_boards, dependent: :destroy
  has_many :players, dependent: :destroy

  validates :name, presence: true
  validates :college, presence: { message: "must be picked to connect a dynasty" }, if: :dynasty_id?
  validate :dynasty_belongs_to_user

  accepts_nested_attributes_for :squads, allow_destroy: false

  def dynasty_connected?
    dynasty_id.present? && college_id.present?
  end

  private

  def dynasty_belongs_to_user
    return if dynasty.blank? || dynasty.user_id == user_id

    errors.add(:dynasty_id, "must be one of your dynasties")
  end
end
