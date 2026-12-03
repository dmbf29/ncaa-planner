class RemoveMirroredFromFromSchedulePicks < ActiveRecord::Migration[8.0]
  def change
    remove_reference :schedule_picks, :mirrored_from, foreign_key: { to_table: :schedule_picks }
  end
end
