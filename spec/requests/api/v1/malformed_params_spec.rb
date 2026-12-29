require "rails_helper"

RSpec.describe "api malformed parameters", type: :request do
  let(:token) { create(:api_token).token }
  let(:item) { create(:item) }
  let(:warehouse) { create(:warehouse) }
  let(:receipt) { { item_id: item.id, warehouse_id: warehouse.id, lot_number: "L-1", quantity: 5 } }

  {
    "a list" => { item_id: [ 1, 2 ] },
    "an object" => { lot_number: { a: 1 } },
    "a null character" => { lot_number: "L\u00001" }
  }.each do |description, value|
    it "refuses #{description} where a single value belongs", openapi: false do
      post_json api_v1_receipts_path, receipt.merge(value), token: token

      expect(response).to have_http_status(:bad_request)
      expect(error_code).to eq("invalid_parameter")
      expect(StockMovement.count).to eq(0)
    end
  end

  it "refuses a list in the query string", openapi: false do
    get "#{api_v1_stock_path}?warehouse_id[]=#{warehouse.id}", headers: api_headers(token)

    expect(response).to have_http_status(:bad_request)
  end

  it "refuses an idempotency key with control characters", openapi: false do
    post_json api_v1_receipts_path, receipt, token: token, idempotency_key: "a\u0000b"

    expect(response).to have_http_status(:bad_request)
    expect(error_code).to eq("invalid_idempotency_key")
  end
end
