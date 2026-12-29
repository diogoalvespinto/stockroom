require "rails_helper"

RSpec.describe Warehouse, type: :model do
  subject(:warehouse) { build(:warehouse) }

  describe "associations" do
    it { is_expected.to have_many(:stock_movements).dependent(:restrict_with_error) }
  end

  describe "validations" do
    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_presence_of(:code) }
    it { is_expected.to validate_uniqueness_of(:code).case_insensitive }
    it { is_expected.to validate_length_of(:code).is_at_most(10) }
  end

  describe ".with_usable_stock_of" do
    let(:item) { create(:item) }

    def stock(warehouse, lot, quantity)
      create(:stock_movement, warehouse: warehouse, lot: lot, quantity: quantity)
    end

    it "adds up the item's lots that can still be issued in each warehouse" do
      lisbon = create(:warehouse)
      stock(lisbon, create(:lot, item: item), 3)
      stock(lisbon, create(:lot, :without_expiry, item: item), 10)
      stock(lisbon, create(:lot, :expired, item: item), 99)
      stock(lisbon, create(:lot), 50)

      expect(described_class.with_usable_stock_of(item).map { |found| [ found, found.usable_quantity ] }).to eq([ [ lisbon, 13 ] ])
    end

    it "leaves out warehouses where the item is used up, expired or missing" do
      used_up = create(:warehouse)
      lot = create(:lot, item: item)
      stock(used_up, lot, 5)
      create(:stock_movement, :issue, warehouse: used_up, lot: lot, quantity: -5)
      stock(create(:warehouse), create(:lot, :expired, item: item), 5)
      stock(create(:warehouse), create(:lot), 5)

      expect(described_class.with_usable_stock_of(item)).to be_empty
    end
  end

  describe "normalization" do
    it { is_expected.to normalize(:code).from(" lis-01 ").to("LIS-01") }
  end
end
