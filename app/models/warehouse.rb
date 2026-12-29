class Warehouse < ApplicationRecord
  has_many :stock_movements, dependent: :restrict_with_error

  normalizes :code, with: ->(code) { code.strip.upcase }

  validates :name, presence: true
  validates :code, presence: true, uniqueness: true, length: { maximum: 10 }

  def self.with_usable_stock_of(item, on: Date.current)
    joins(stock_movements: :lot)
      .merge(Lot.where(item: item).usable_on(on))
      .group(:id)
      .having("SUM(stock_movements.quantity) > 0")
      .select("warehouses.*", "SUM(stock_movements.quantity) AS usable_quantity")
  end
end
