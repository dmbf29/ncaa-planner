class AddPreseasonRatingsToCollegeSeasons < ActiveRecord::Migration[8.0]
  def change
    add_column :college_seasons, :preseason_overall, :integer
    add_column :college_seasons, :preseason_offense, :integer
    add_column :college_seasons, :preseason_defense, :integer
  end
end
