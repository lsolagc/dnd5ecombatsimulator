class AddUnlimitedUsesToClassFeatureUnlocks < ActiveRecord::Migration[8.0]
  def change
    add_column :class_feature_unlocks, :unlimited_uses, :boolean, default: false, null: false
  end
end
