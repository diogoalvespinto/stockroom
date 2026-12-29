require "rails_helper"

RSpec.describe "api items and lots", type: :request do
  let(:token) { create(:api_token).token }

  describe "GET /api/v1/items" do
    it "lists the items ordered by sku" do
      gloves = create(:item, sku: "GLV-1", name: "Gloves", unit_of_measure: "box", reorder_level: 20)
      create(:item, sku: "MSK-1")

      get api_v1_items_path, headers: api_headers(token)

      expect(response.parsed_body["items"].pluck("sku")).to eq(%w[GLV-1 MSK-1])
      expect(response.parsed_body["items"].first).to eq(
        "id" => gloves.id, "sku" => "GLV-1", "name" => "Gloves", "unit_of_measure" => "box", "reorder_level" => 20
      )
    end
  end

  describe "paging" do
    before { stub_const("CursorPagination::PER_PAGE", 2) }

    def walk(path, key, attribute)
      cursor = nil
      Array.new(4) do
        get path, params: { after: cursor }.compact, headers: api_headers(token)
        cursor = response.parsed_body["next_cursor"]
        page = response.parsed_body[key].pluck(attribute)
        break [ *@pages, page ] unless cursor

        (@pages ||= []) << page
      end
    end

    it "walks the items by sku with the next_cursor of each page" do
      %w[C-1 A-1 D-1 B-1 E-1].each { |sku| create(:item, sku: sku) }

      expect(walk(api_v1_items_path, "items", "sku")).to eq([ %w[A-1 B-1], %w[C-1 D-1], %w[E-1] ])
    end

    it "walks the lots in fefo order, through equal and missing expiry dates" do
      item = create(:item)
      day = Date.new(2027, 1, 1)
      { "NONE-1" => nil, "LATE" => day + 1, "TIE-1" => day, "TIE-2" => day, "NONE-2" => nil }.each do |lot_number, expiry_date|
        create(:lot, item: item, lot_number: lot_number, expiry_date: expiry_date)
      end

      expect(walk(api_v1_item_lots_path(item), "lots", "lot_number")).to eq([ %w[TIE-1 TIE-2], %w[LATE NONE-1], %w[NONE-2] ])
    end

    it "refuses a cursor from another item's lots" do
      cursor = Base64.urlsafe_encode64(create(:lot).id.to_s)

      get api_v1_item_lots_path(create(:item), after: cursor), headers: api_headers(token)

      expect(response).to have_http_status(:bad_request)
    end
  end

  describe "GET /api/v1/items/:item_id/lots" do
    let(:item) { create(:item) }

    it "lists the item's lots in fefo order" do
      later = create(:lot, item: item, expiry_date: Date.new(2027, 5, 1))
      sooner = create(:lot, item: item, expiry_date: Date.new(2027, 1, 1))
      create(:lot)

      get api_v1_item_lots_path(item), headers: api_headers(token)

      expect(response.parsed_body["lots"].pluck("id")).to eq([ sooner.id, later.id ])
    end

    it "answers 404 for an unknown item" do
      get api_v1_item_lots_path(item_id: 0), headers: api_headers(token)

      expect(response).to have_http_status(:not_found)
      expect(error_code).to eq("not_found")
    end
  end
end
