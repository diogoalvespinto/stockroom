require "rails_helper"

RSpec.describe PurgeExpiredSessionsJob do
  it "deletes sessions older than 30 days and keeps the rest" do
    create(:session, created_at: 31.days.ago)
    recent = create(:session, created_at: 29.days.ago)

    described_class.perform_now

    expect(Session.all).to contain_exactly(recent)
  end
end
