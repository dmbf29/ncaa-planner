class LinkTeamsToDynasties < ActiveRecord::Migration[8.0]
  def change
    # A planner team can follow one school (teams.college_id) in one dynasty.
    add_reference :teams, :dynasty, foreign_key: true
    add_column :teams, :auto_import_signed_recruits, :boolean, default: false, null: false

    # Which dynasty person a planner player is, once known, so later syncs don't depend on names alone.
    add_reference :players, :student, foreign_key: { on_delete: :nullify }
    add_reference :players, :signed_recruit, foreign_key: { on_delete: :nullify }
  end
end
