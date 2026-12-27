# Where a player is from, from Dynasty API's rosters. It never changes, so it's on the student rather than each season.
class AddHomeToStudents < ActiveRecord::Migration[8.0]
  def change
    add_column :students, :home_state, :string
    add_column :students, :hometown, :string
  end
end
