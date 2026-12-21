require "rails_helper"

RSpec.describe "api tokens", type: :request do
  let(:user) { create(:user) }

  it "asks visitors to sign in first" do
    get api_tokens_path

    expect(response).to redirect_to(new_session_path)
  end

  it "lists only the signed-in user's tokens" do
    create(:api_token, user: user, name: "Mine")
    create(:api_token, name: "Someone else's")
    sign_in_as(user)

    get api_tokens_path

    expect(response.body).to include("Mine")
    expect(response.body).not_to include("Someone else")
  end

  describe "POST /api_tokens" do
    before { sign_in_as(user) }

    it "creates a token for the signed-in user and shows it once" do
      expect { post api_tokens_path, params: { api_token: { name: "ERP" } } }
        .to change(user.api_tokens, :count).by(1)

      expect(response).to have_http_status(:created)
      token = response.parsed_body.at_css("#new_token").text
      expect(ApiToken.authenticate(token)).to eq(user.api_tokens.last)

      get api_tokens_path

      expect(response.body).not_to include(token)
    end

    it "explains a missing name" do
      post api_tokens_path, params: { api_token: { name: "" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Name can&#39;t be blank")
    end
  end

  describe "POST /api_tokens/:id/revocation" do
    before { sign_in_as(user) }

    it "revokes one of the user's tokens" do
      api_token = create(:api_token, user: user)

      post api_token_revocation_path(api_token)

      expect(response).to redirect_to(api_tokens_path)
      expect(api_token.reload).to be_revoked
    end

    it "does not reveal or revoke another user's token" do
      other_token = create(:api_token)

      post api_token_revocation_path(other_token)

      expect(response).to have_http_status(:not_found)
      expect(other_token.reload).not_to be_revoked
    end
  end
end
