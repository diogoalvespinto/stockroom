require "rails_helper"

RSpec.describe "content security policy", type: :request do
  it "only lets pages load scripts and styles from the app or with the page's nonce" do
    get new_session_path

    policy = response.headers["Content-Security-Policy"]
    nonce = response.parsed_body.at_css("meta[name=csp-nonce]")["content"]

    expect(policy).to include("default-src 'self'", "object-src 'none'", "frame-ancestors 'none'")
    expect(policy).to include("script-src 'self' 'nonce-#{nonce}'", "style-src 'self' 'nonce-#{nonce}'")
  end

  it "uses a new nonce on every response" do
    nonces = Array.new(2) do
      get new_session_path
      response.parsed_body.at_css("meta[name=csp-nonce]")["content"]
    end

    expect(nonces.uniq.size).to eq(2)
  end
end
