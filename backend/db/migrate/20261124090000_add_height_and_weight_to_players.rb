class AddHeightAndWeightToPlayers < ActiveRecord::Migration[8.0]
  def change
    add_column :players, :height_inches, :integer
    add_column :players, :weight_lbs, :integer
  end
end
