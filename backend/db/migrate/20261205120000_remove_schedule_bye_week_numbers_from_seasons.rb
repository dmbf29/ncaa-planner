# Byes aren't set per season any more: each coached team plays 12 games and its byes are the open weeks left empty.
class RemoveScheduleByeWeekNumbersFromSeasons < ActiveRecord::Migration[8.0]
  def change
    remove_column :seasons, :schedule_bye_week_numbers, :jsonb, default: [], null: false
  end
end
