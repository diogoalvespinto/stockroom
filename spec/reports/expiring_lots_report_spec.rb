require "rails_helper"

RSpec.describe ExpiringLotsReport do
  let(:today) { Date.new(2026, 10, 26) }
  let(:warehouse) { create(:warehouse) }

  def lot_in_stock(lot_number, expiry_date, quantity: 5)
    create(:lot, lot_number: lot_number, expiry_date: expiry_date).tap do |lot|
      create(:stock_movement, lot: lot, warehouse: warehouse, quantity: quantity)
    end
  end

  it "lists lots in stock that expire within the window, soonest first" do
    lot_in_stock("LATER", today + 30)
    lot_in_stock("TODAY", today)
    lot_in_stock("OUTSIDE", today + 31)
    lot_in_stock("EXPIRED", today - 1)
    create(:lot, lot_number: "NO-STOCK", expiry_date: today + 3)

    report = described_class.new(within_days: 30, on: today)

    expect(report.page(1).rows.map { |row| row.lot.lot_number }).to eq(%w[TODAY LATER])
    expect(report.after(nil).rows.map { |row| row.lot.lot_number }).to eq(%w[TODAY LATER])
  end

  it "leaves out lots that have been used up" do
    create(:stock_movement, :issue, lot: lot_in_stock("USED", today + 3), warehouse: warehouse, quantity: -5)
    report = described_class.new(on: today)

    expect(report.page(1).rows).to be_empty
    expect(report.after(nil).rows).to be_empty
  end

  describe "#after" do
    it "visits every lot and warehouse once, whatever the page size" do
      lots = [ 2, 1, 1, 3 ].map.with_index { |days, n| lot_in_stock("L-#{n}", today + days, quantity: n + 1) }
      other = create(:warehouse)
      lots.each { |lot| create(:stock_movement, lot: lot, warehouse: other, quantity: 9) }
      expected = lots.values_at(1, 2, 0, 3).flat_map { |lot| [ [ lot, warehouse ], [ lot, other ] ] }

      (1..3).each do |per|
        visited = []
        position = nil
        loop do
          page = described_class.new(on: today).after(position, per: per)
          visited.concat(page.rows.map { |row| [ row.lot, row.warehouse ] })
          break if page.last?

          position = [ page.rows.last.lot.expiry_date, page.rows.last.lot.id, page.rows.last.warehouse.id ]
        end

        expect(visited).to eq(expected)
      end
    end
  end

  it "counts the days left until each lot expires" do
    report = described_class.new(on: today)

    expect(report.days_left(build(:lot, expiry_date: today + 3))).to eq(3)
  end
end
