class AddStartersCountToPositionBoards < ActiveRecord::Migration[8.0]
  def up
    add_column :position_boards, :starters_count, :integer, default: 1, null: false

    # Positions that start more than one player in a base set.
    { "WR" => 3, "DT" => 2, "CB" => 2 }.each do |name, count|
      execute "UPDATE position_boards SET starters_count = #{count} WHERE UPPER(name) = '#{name}'"
    end
  end

  def down
    remove_column :position_boards, :starters_count
  end
end
