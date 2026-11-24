# Weeks 18 and 19 hold nothing but CFP games, so they're named for them instead of "Bowl Week 3" / "Bowl Week 4".
class RenameCfpOnlyPostseasonWeeks < ActiveRecord::Migration[8.0]
  NAMES = { 18 => [ "Bowl Week 3", "CFP Semifinals" ], 19 => [ "Bowl Week 4", "National Championship" ] }.freeze

  def up
    NAMES.each do |number, (old_name, new_name)|
      execute "UPDATE weeks SET name = '#{new_name}' WHERE post_season AND number = #{number} AND name = '#{old_name}'"
    end
  end

  def down
    NAMES.each do |number, (old_name, new_name)|
      execute "UPDATE weeks SET name = '#{old_name}' WHERE post_season AND number = #{number} AND name = '#{new_name}'"
    end
  end
end
