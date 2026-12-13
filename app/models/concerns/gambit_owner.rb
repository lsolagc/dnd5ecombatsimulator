module GambitOwner
  extend ActiveSupport::Concern

  included do
    has_many :gambits, -> { order(:position) }, as: :owner, dependent: :destroy
  end

  # One transaction holding a row lock on the owner, so two concurrent requests can't both read the same
  # positions and write duplicates or gaps. The block reads the gambits after the lock (lock! reloads).
  def with_gambits_locked(&)
    transaction do
      lock!
      yield
    end
  end

  def add_gambit(attributes)
    with_gambits_locked do
      Gambit.new(attributes.to_h.merge(owner: self, position: gambits.count + 1)).tap(&:save)
    end
  end

  def move_gambit(gambit, direction)
    step = { "up" => -1, "down" => 1 }.fetch(direction.to_s)
    with_gambits_locked do
      list = gambits.to_a
      index = list.index(gambit) or raise ActiveRecord::RecordNotFound, "Gambit #{gambit.id} não é deste dono"
      other = index + step
      next false unless other.between?(0, list.size - 1)

      list[index], list[other] = list[other], list[index]
      rewrite_gambit_positions(list)
    end
  end

  def reorder_gambits(ids)
    with_gambits_locked do
      by_id = gambits.index_by(&:id)
      ids.sort == by_id.keys.sort && rewrite_gambit_positions(by_id.values_at(*ids))
    end
  end

  def remove_gambit(gambit)
    with_gambits_locked do
      gambits.find(gambit.id).destroy!
      rewrite_gambit_positions(gambits.reload)
    end
  end

  def copy_gambits_from(other)
    with_gambits_locked do
      rules = other.gambits.reorder(:position).map { |rule| rule.attributes.slice(*Gambit::SNAPSHOT_ATTRIBUTES).except("position") }
      next false if rules.empty?

      replace_gambits(rules)
      true
    end
  ensure
    gambits.reset
  end

  def replace_gambits(list_of_attributes)
    with_gambits_locked do
      gambits.delete_all
      list_of_attributes.each.with_index(1).map do |attributes, position|
        Gambit.create!(attributes.to_h.symbolize_keys.merge(owner: self, position:))
      end
    end
  ensure
    gambits.reset
  end

  private

    # The unique position constraint is deferred to the commit. Call it inside with_gambits_locked.
    def rewrite_gambit_positions(list)
      list.each.with_index(1) { |gambit, position| gambit.update_columns(position:, updated_at: Time.current) }
      true
    end
end
