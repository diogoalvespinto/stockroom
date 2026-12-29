class StockOnHandReport
  PER_PAGE = 50
  MAX_PAGE = 100_000

  Row = Data.define(:warehouse, :lot, :quantity) do
    def item
      lot.item
    end
  end

  BY_LOCATION = [ "warehouses.code", "items.sku", "lots.expiry_date ASC NULLS LAST", "lots.id" ].freeze
  BY_EXPIRY = [ "lots.expiry_date ASC NULLS LAST", "warehouses.code", "items.sku", "lots.id" ].freeze

  Page = Data.define(:rows, :number, :total_pages) do
    def last?
      number >= total_pages
    end

    def window(around: 3)
      shown = [ 1, *(number - around)..(number + around), total_pages ].select { |n| n.between?(1, total_pages) }.uniq.sort

      shown.flat_map.with_index do |n, index|
        case index.zero? ? 1 : n - shown[index - 1]
        when 2 then [ n - 1, n ]
        when 3.. then [ :gap, n ]
        else [ n ]
        end
      end
    end
  end

  CursorPage = Data.define(:rows, :last) do
    alias_method :last?, :last

    def next_after
      [ rows.last.warehouse.id, rows.last.lot.id ] unless last?
    end
  end

  def self.build(sums)
    warehouses = Warehouse.where(id: sums.map(&:first)).index_by(&:id)
    lots = Lot.includes(:item).where(id: sums.map(&:second)).index_by(&:id)

    sums.map do |warehouse_id, lot_id, quantity, *|
      Row.new(warehouse: warehouses.fetch(warehouse_id), lot: lots.fetch(lot_id), quantity: quantity)
    end
  end

  def self.cursor_page(sums, per:)
    CursorPage.new(rows: build(sums.first(per)), last: sums.size <= per)
  end

  def initialize(warehouse: nil, lots: nil, order: BY_LOCATION)
    @warehouse = warehouse
    @lots = lots
    @order = order
  end

  def page(number, per: PER_PAGE)
    number = number.clamp(1, MAX_PAGE)
    found = sums(in_display_order.limit(per).offset((number - 1) * per), Arel.sql("COUNT(*) OVER ()"))
    total = found.first&.last || count

    Page.new(rows: self.class.build(found), number: number, total_pages: total.fdiv(per).ceil)
  end

  def after(position, per: PER_PAGE)
    scope = balances.order(:warehouse_id, :lot_id).limit(per + 1)
    scope = scope.where("(stock_movements.warehouse_id, stock_movements.lot_id) > (?, ?)", *position) if position

    self.class.cursor_page(scope.pluck(:warehouse_id, :lot_id, "SUM(quantity)"), per: per)
  end

  private
    def balances
      scope = StockMovement.group(:warehouse_id, :lot_id).having("SUM(quantity) > 0")
      scope = scope.where(warehouse: @warehouse) if @warehouse
      scope = scope.where(lot: @lots) if @lots
      scope
    end

    def in_display_order
      StockMovement
        .from(balances.select(:warehouse_id, :lot_id, "SUM(quantity) AS quantity"), :stock_movements)
        .joins(:warehouse, lot: :item)
        .order(*@order)
    end

    def sums(scope, *extra)
      scope.pluck("stock_movements.warehouse_id", "stock_movements.lot_id", "stock_movements.quantity", *extra)
    end

    def count
      StockMovement.from(balances.select(:warehouse_id, :lot_id), :stock_movements).count
    end
end
