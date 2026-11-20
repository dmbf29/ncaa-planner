# Every poll Dynasty Rewired captures for a week (media, coaches, playoff), alongside CollegeWeekRanking, which stays
# the one Top 25 the shows use (media before CFP_FIRST_WEEK, the CFP poll from then on). Same "poll entering that
# week" convention as CollegeWeekRanking.
class CreatePollRankings < ActiveRecord::Migration[8.0]
  def change
    create_table :poll_rankings do |t|
      t.references :week, null: false, foreign_key: true
      t.references :college, null: false, foreign_key: true
      t.string :poll, null: false
      t.integer :ranking, null: false
      t.timestamps
    end
    add_index :poll_rankings, [ :week_id, :poll, :college_id ], unique: true
    add_index :poll_rankings, [ :week_id, :poll, :ranking ], unique: true
  end
end
