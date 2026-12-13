class GambitPreset < ApplicationRecord
  include GambitOwner

  NAME_TAKEN = "Já existe um preset com esse nome"

  normalizes :name, with: ->(name) { name.strip }

  # Case-insensitive, like the unique index on lower(name).
  validates :name, presence: { message: "Dê um nome ao preset" },
                   uniqueness: { case_sensitive: false, message: NAME_TAKEN }
end
