# Each recruit's recruiting state as of one Dynasty API period (RecruitSnapshot), and the API's recruit id on signings.
class CreateRecruitSnapshots < ActiveRecord::Migration[8.0]
  def change
    create_table :recruit_snapshots do |t|
      t.references :season, null: false, foreign_key: true
      t.references :week, foreign_key: true
      t.integer :dynasty_api_period_id, null: false
      t.string :period_label, null: false
      t.bigint :prospect_key, null: false
      t.integer :national_rank
      t.string :name
      t.string :position
      t.integer :stars
      t.string :stage
      t.boolean :signed, null: false, default: false
      t.references :committed_college, foreign_key: { to_table: :colleges }
      t.jsonb :top_schools, null: false, default: []
      t.boolean :final, null: false, default: false
      t.timestamps
    end
    add_index :recruit_snapshots, %i[season_id prospect_key dynasty_api_period_id], unique: true, name: "index_recruit_snapshots_uniqueness"
    add_index :recruit_snapshots, %i[season_id dynasty_api_period_id]

    add_column :signed_recruits, :dynasty_api_prospect_key, :bigint
    add_index :signed_recruits, :dynasty_api_prospect_key
  end
end
