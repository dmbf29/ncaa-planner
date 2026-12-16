class AddDynastyApiPlayerKeyToStudentSeasons < ActiveRecord::Migration[8.0]
  def change
    add_column :student_seasons, :dynasty_api_player_key, :string
    add_index :student_seasons, :dynasty_api_player_key
  end
end
