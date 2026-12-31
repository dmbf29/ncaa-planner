# Suggested targets the user turned down (RecruitSuggestions), as "season year:prospect key". On teams because that's
# a planner table: production owns it, so a dynasty push never wipes the choices.
class AddDismissedProspectsToTeams < ActiveRecord::Migration[8.0]
  def change
    add_column :teams, :dismissed_prospects, :jsonb, default: [], null: false
  end
end
