# A monster's gambit action: one of its attacks (action_kind 3).
class AddMonsterFeatureToGambits < ActiveRecord::Migration[8.0]
  def change
    add_reference :gambits, :monster_feature, foreign_key: true

    remove_check_constraint :gambits,
      "(action_kind = 0 AND class_feature_id IS NULL AND spell_id IS NULL) OR " \
      "(action_kind = 1 AND class_feature_id IS NOT NULL AND spell_id IS NULL) OR " \
      "(action_kind = 2 AND class_feature_id IS NULL AND spell_id IS NOT NULL)",
      name: "gambits_action_consistency"
    add_check_constraint :gambits,
      "action_kind BETWEEN 0 AND 3 AND (class_feature_id IS NOT NULL) = (action_kind = 1) AND " \
      "(spell_id IS NOT NULL) = (action_kind = 2) AND (monster_feature_id IS NOT NULL) = (action_kind = 3)",
      name: "gambits_action_consistency"
  end
end
