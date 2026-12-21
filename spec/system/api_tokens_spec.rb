require "rails_helper"

RSpec.describe "API tokens", type: :system do
  let(:user) { create(:user) }

  it "creates a token, shows it once and lists it" do
    sign_in_as(user)
    click_on "API tokens"
    fill_in "Name", with: "ERP integration"
    click_on "Create token"

    expect(page).to have_text("Copy the token for ERP integration now")
    token = find("#new_token").text

    click_on "API tokens"

    expect(page).to have_no_text(token)
    expect(page).to have_css("tr", text: /ERP integration.*Never.*Active/)
  end

  it "shows when a token was last used" do
    create(:api_token, user: user, name: "Scanner", last_used_at: Time.zone.local(2026, 12, 1, 9, 30))
    sign_in_as(user)
    click_on "API tokens"

    expect(page).to have_css("tr", text: /Scanner.*01 Dec 09:30/)
  end

  it "revokes a token after confirming", :js do
    create(:api_token, user: user, name: "Old laptop")
    sign_in_as(user)
    click_on "API tokens"

    accept_confirm("Revoke Old laptop? Requests using it will be refused.") { click_on "Revoke" }

    expect(page).to have_text("Revoked Old laptop")
    expect(page).to have_css("tr", text: /Old laptop.*Revoked/)
    expect(page).to have_no_button("Revoke")
  end
end
