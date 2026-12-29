require "rails_helper"

RSpec.describe "api rate limit", type: :request do
  let(:api_token) { create(:api_token) }

  def use_up_the_limit
    allow(Rails.cache).to receive(:increment).and_wrap_original do |original, key, amount, **options|
      original.call(key, amount, **options)
      original.call(key, Api::V1::BaseController::REQUESTS_PER_MINUTE - 1, **options)
    end
    get api_v1_warehouses_path, headers: api_headers(api_token.token)
    allow(Rails.cache).to receive(:increment).and_call_original
  end

  it "refuses a token that goes over the limit, on every endpoint, and says when to retry" do
    use_up_the_limit
    expect(response).to have_http_status(:ok)

    get api_v1_items_path, headers: api_headers(api_token.token)

    expect(response).to have_http_status(:too_many_requests)
    expect(response.headers["Retry-After"]).to eq("60")
    expect(error_code).to eq("rate_limited")
  end

  it "does not slow down other tokens" do
    use_up_the_limit

    get api_v1_warehouses_path, headers: api_headers(create(:api_token).token)

    expect(response).to have_http_status(:ok)
  end

  it "lets the token in again after a minute" do
    use_up_the_limit

    travel 61.seconds do
      get api_v1_warehouses_path, headers: api_headers(api_token.token)
    end

    expect(response).to have_http_status(:ok)
  end
end
