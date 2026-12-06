# Jersey number from Dynasty Rewired's roster capture; used by the Team Builder CSV export.
class AddJerseyToStudentSeasons < ActiveRecord::Migration[8.0]
  def change
    add_column :student_seasons, :jersey, :integer
  end
end
