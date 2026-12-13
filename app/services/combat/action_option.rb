module Combat
  ActionOption = Data.define(:type, :weapons, :monster_feature, :class_feature, :spell, :payload, :uses_remaining, :target, :gambit) do
    def initialize(type:, weapons: nil, monster_feature: nil, class_feature: nil, spell: nil, payload: nil, uses_remaining: nil, target: nil, gambit: nil)
      super
    end

    def chosen_by_gambit? = !gambit.nil?
    def spell? = type == :cast_spell
    def action_surge? = type == :action_surge
    def maneuver? = type == :class_feature && payload["applies_to"] == "weapon_attack"
  end
end
