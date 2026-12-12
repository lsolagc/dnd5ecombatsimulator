# The gambit rule's test is a criterion (issue #43). The experiments saved it under "condition" (gambit_settings and
# the runs' logs): they were disposable test data, so they go instead of being converted (user decision, 2026-12-08).
class RenameGambitConditionToCriterion < ActiveRecord::Migration[8.0]
  def change
    rename_column :gambits, :condition, :criterion
    rename_column :gambits, :condition_value, :criterion_value

    reversible do |direction|
      direction.up { execute "DELETE FROM simulation_batches" } # the runs go with them (on delete cascade)
    end
  end
end
