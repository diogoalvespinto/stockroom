class StockMovement < ApplicationRecord
  belongs_to :lot
  belongs_to :warehouse
  belongs_to :user

  enum :kind, {
    receipt: "receipt",
    issue: "issue",
    transfer_out: "transfer_out",
    transfer_in: "transfer_in",
    adjustment: "adjustment"
  }, validate: true

  validates :quantity, numericality: {
    only_integer: true, other_than: 0,
    greater_than_or_equal_to: -Stock::Operation::MAX_QUANTITY, less_than_or_equal_to: Stock::Operation::MAX_QUANTITY
  }
  validates :reason, length: { maximum: 500 }
  validates :quantity, numericality: { greater_than: 0 }, if: -> { receipt? || transfer_in? }
  validates :quantity, numericality: { less_than: 0 }, if: -> { issue? || transfer_out? }
  validates :reason, presence: true, if: :adjustment?
  validates :transfer_id, presence: true, if: -> { transfer_out? || transfer_in? }
  validates :transfer_id, absence: true, unless: -> { transfer_out? || transfer_in? }

  def self.on_hand_in_lot
    where("stock_movements.lot_id = lots.id")
      .group(:warehouse_id)
      .having("SUM(stock_movements.quantity) > 0")
      .select(:warehouse_id, "SUM(stock_movements.quantity) AS quantity")
  end

  def self.balance(warehouse:, lot:)
    where(warehouse: warehouse, lot: lot).sum(:quantity)
  end

  def self.balances(warehouse:, lots:)
    where(warehouse: warehouse, lot: lots).group(:lot_id).sum(:quantity)
  end

  def readonly?
    persisted? || super
  end
end
