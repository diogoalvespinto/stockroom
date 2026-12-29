class ExpiringLotsReport
  WINDOWS = [ 7, 14, 30, 60, 90 ].freeze
  DEFAULT_WINDOW = 30

  attr_reader :within_days, :on

  def initialize(within_days: DEFAULT_WINDOW, on: Date.current)
    @within_days = within_days
    @on = on
  end

  def lots
    Lot.where(expiry_date: on..(on + within_days))
  end

  def page(number)
    StockOnHandReport.new(lots: lots, order: StockOnHandReport::BY_EXPIRY).page(number)
  end

  def after(position, per: StockOnHandReport::PER_PAGE)
    scope = lots
      .joins("CROSS JOIN LATERAL (#{StockMovement.on_hand_in_lot.to_sql}) on_hand")
      .order("lots.expiry_date", "lots.id", "on_hand.warehouse_id")
      .limit(per + 1)
    if position
      scope = scope
        .where("(lots.expiry_date, lots.id) >= (?, ?)", *position.first(2))
        .where("(lots.expiry_date, lots.id, on_hand.warehouse_id) > (?, ?, ?)", *position)
    end

    StockOnHandReport.cursor_page(scope.pluck("on_hand.warehouse_id", "lots.id", "on_hand.quantity"), per: per)
  end

  def days_left(lot)
    (lot.expiry_date - on).to_i
  end
end
