class BelowReorderLevelReport
  Row = Data.define(:item, :usable_quantity) do
    def shortfall
      item.reorder_level - usable_quantity
    end
  end

  def initialize(on: Date.current)
    @on = on
  end

  def rows
    Item
      .with(usable: usable_quantities)
      .joins("LEFT JOIN usable ON usable.item_id = items.id")
      .where("items.reorder_level > COALESCE(usable.quantity, 0)")
      .order(Arel.sql("items.reorder_level - COALESCE(usable.quantity, 0) DESC"), :sku)
      .select("items.*", "COALESCE(usable.quantity, 0) AS usable_quantity")
      .map { |item| Row.new(item: item, usable_quantity: item.usable_quantity.to_i) }
  end

  private
    def usable_quantities
      StockMovement.joins(:lot).merge(Lot.usable_on(@on))
        .group("lots.item_id").select("lots.item_id", "SUM(stock_movements.quantity) AS quantity")
    end
end
