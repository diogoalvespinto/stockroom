require "rails_helper"

RSpec.describe Session, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:user) }
  end

  describe "lifetime" do
    let!(:recent) { create(:session, created_at: 29.days.ago) }
    let!(:old) { create(:session, created_at: 31.days.ago) }

    it "separates sessions younger than 30 days from expired ones" do
      expect(described_class.active).to contain_exactly(recent)
      expect(described_class.expired).to contain_exactly(old)
    end
  end
end
