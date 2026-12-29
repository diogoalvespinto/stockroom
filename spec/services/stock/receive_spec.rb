require "rails_helper"

RSpec.describe Stock::Receive do
  let(:item) { create(:item) }
  let(:warehouse) { create(:warehouse) }
  let(:user) { create(:user) }
  let(:expiry_date) { Date.new(2027, 6, 30) }

  def receive_stock(quantity: 10, lot_number: "L-100", expiry_date: self.expiry_date)
    described_class.call(
      item: item, warehouse: warehouse, lot_number: lot_number,
      expiry_date: expiry_date, quantity: quantity, user: user
    )
  end

  context "with a new lot number" do
    it "creates the lot and records a receipt" do
      movement = receive_stock

      expect(movement).to have_attributes(kind: "receipt", quantity: 10, warehouse: warehouse, user: user)
      expect(movement.lot).to have_attributes(item: item, lot_number: "L-100", expiry_date: expiry_date)
    end

    it "creates a lot without an expiry date" do
      expect(receive_stock(expiry_date: nil).lot.expiry_date).to be_nil
    end

    it "accepts the expiry date as an ISO 8601 string" do
      expect(receive_stock(expiry_date: "2027-06-30").lot.expiry_date).to eq(expiry_date)
    end
  end

  context "with an existing lot" do
    let!(:lot) { create(:lot, item: item, lot_number: "L-100", expiry_date: expiry_date) }

    it "adds to that lot, matching the lot number however it is typed" do
      expect { receive_stock(lot_number: " l-100 ") }.not_to change(Lot, :count)

      expect(StockMovement.balance(warehouse: warehouse, lot: lot)).to eq(10)
    end

    it "rejects a different expiry date" do
      expect { receive_stock(expiry_date: expiry_date + 1) }
        .to raise_error(Stock::ExpiryMismatch, "Lot L-100 already exists with expiry date 2027-06-30")

      expect(StockMovement.count).to eq(0)
    end
  end

  it "rejects a quantity beyond the most one movement can hold" do
    expect { receive_stock(quantity: "99999999999999999999") }
      .to raise_error(Stock::InvalidRequest, "Quantity cannot exceed 1000000")
  end

  it "accepts a quantity typed into a form" do
    expect(receive_stock(quantity: "12").quantity).to eq(12)
  end

  it "reads a quantity with leading zeros as a decimal number" do
    expect(receive_stock(quantity: "010").quantity).to eq(10)
  end

  [ 0, -5, 2.5, "ten", "0x10", "1_0", nil ].each do |quantity|
    it "rejects a quantity of #{quantity.inspect} without creating the lot" do
      expect { receive_stock(quantity: quantity) }
        .to raise_error(Stock::InvalidRequest, "Quantity must be a positive whole number")

      expect(Lot.count).to eq(0)
    end
  end

  [ "next spring", "03/04/2027", "2027-02-30", "99999-01-01", 20270101 ].each do |expiry_date|
    it "rejects an expiry date of #{expiry_date.inspect}" do
      expect { receive_stock(expiry_date: expiry_date) }
        .to raise_error(Stock::InvalidRequest, "Expiry date must be a valid date in the YYYY-MM-DD format")
    end
  end

  context "with a concurrent receipt" do
    include_context "with committed data"

    it "adds to the lot that the other receipt creates between the lookup and the validation" do
      item
      allow(item.lots).to receive(:find_or_create_by!).and_wrap_original do |original, *args, &block|
        original.call(*args) do |lot|
          block.call(lot)
          Thread.new { Lot.insert!({ item_id: item.id, lot_number: "L-100", expiry_date: expiry_date }) }.join
        end
      end

      expect(receive_stock.lot).to eq(Lot.sole)
    end
  end

  it "does not retry when the lot number itself is invalid" do
    expect { receive_stock(lot_number: "L" * 51) }.to raise_error(ActiveRecord::RecordInvalid, /too long/)
  end

  it "retries when a concurrent receipt creates the same lot first" do
    attempts = 0
    allow(Lot).to receive(:transaction).and_wrap_original do |original, *args, **options, &block|
      attempts += 1
      raise ActiveRecord::RecordNotUnique, "duplicate key" if attempts == 1

      original.call(*args, **options, &block)
    end

    expect { receive_stock }.to change(Lot, :count).by(1)
  end
end
