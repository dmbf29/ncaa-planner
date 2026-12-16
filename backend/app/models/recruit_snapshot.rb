# One high school/JUCO recruit's recruiting state as of one Dynasty API period (/recruits?period=N), saved by the
# league sync's Recruit Interest section (DynastyApi::RecruitInterest). The live pool (LeagueSync.recruit_pool) only
# ever shows the newest week; these rows are what let us look back: how a school's influence on a recruit grew, when
# a recruit narrowed his list, who he was leaning to before he committed.
#
# `top_schools` is the recruit's top 5 at that period, highest influence first:
#   [{ "college_id" => (our College, nil when the API's name isn't one), "name" => (our name, else the API's),
#      "influence" => total, "gain" => influence added that week }]
# `stage` is the API's text ("Open", "Top 5", "Top 3", "Battle", "Verbal", "Committed"); `signed` is separate.
#
# Only the season being recruited is kept week by week: once a later season's in-season weeks are recorded, an
# earlier season is squashed to one `final` row per recruit (his last snapshot), which keeps the table to about one
# season's weeks (~4,100 rows a week) plus ~4,100 rows per past season.
class RecruitSnapshot < ApplicationRecord
  belongs_to :season
  belongs_to :week, optional: true
  belongs_to :committed_college, class_name: "College", optional: true

  validates :prospect_key, :dynasty_api_period_id, :period_label, presence: true

  # Collapses a season to each recruit's last snapshot, marked final. Returns how many rows were deleted.
  def self.squash!(season)
    rows = where(season: season)
    latest = rows.reorder(:prospect_key, dynasty_api_period_id: :desc).select("DISTINCT ON (prospect_key) id")
    transaction do
      deleted = rows.where.not(id: latest).delete_all
      rows.where(final: false).update_all(final: true, updated_at: Time.current)
      deleted
    end
  end

  # Squashes every earlier season of this season's dynasty that still has weekly rows.
  def self.squash_before!(season)
    earlier = joins(:season).where(final: false, seasons: { dynasty_id: season.dynasty_id }).where("seasons.year < ?", season.year)
    Season.where(id: earlier.distinct.select(:season_id)).sum { |old| squash!(old) }
  end
end
