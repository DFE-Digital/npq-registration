require "rails_helper"

RSpec.describe Admin::UserHistoryComponent, :versioning, type: :component do
  subject { render_inline described_class.new(record: user) }

  let(:user) { create(:user, trn: nil, preferred_name: "Jon") }
  let(:whodunnit) { "some user" }
  let(:titles) { subject.css(".moj-timeline__title").map { _1.text.strip } }

  before { PaperTrail.request.whodunnit = whodunnit }

  context "when there have been no changes" do
    it { is_expected.to have_text("No changes have been made to this user") }
  end

  context "when the user has changed" do
    before do
      travel_to Time.zone.local(2025, 1, 1, 14, 0, 0)
      user.update!(full_name: "New Name", email: "new@example.com", trn: "1234567", trn_verified: true, previous_names: %w[Old Older])
    end

    it "shows each change with readable labels and values" do
      expect(titles).to contain_exactly(
        "Full name changed to New Name",
        "Email changed to new@example.com",
        "TRN changed to 1234567",
        "TRN verified changed to yes",
        "Previous names changed to Old, Older",
      )
    end

    it "shows who made the change and when" do
      expect(subject).to have_css(".moj-timeline__byline", text: "by some user, 1 Jan 2025 2:00pm", count: 5)
    end

    context "when values are cleared" do
      before { user.update!(preferred_name: nil, previous_names: []) }

      it "shows they were cleared" do
        expect(titles).to include("Preferred name cleared", "Previous names cleared")
      end
    end

    context "when the change was made by an admin" do
      let(:admin) { create(:admin) }
      let(:whodunnit) { "Admin #{admin.id}" }

      it { is_expected.to have_css(".moj-timeline__byline", text: "by #{admin.full_name}", count: 5) }
    end

    context "when there is no whodunnit" do
      let(:whodunnit) { nil }

      it { is_expected.to have_css(".moj-timeline__byline", text: "by unknown", count: 5) }
    end
  end

  context "when old versions contain ignored columns" do
    before do
      user.update!(full_name: "New Name")
      user.versions.create!(event: "update", whodunnit:, object_changes: {
        "national_insurance_number" => [nil, "QQ123456C"],
        "date_of_birth" => [nil, "1990-01-02"],
        "raw_tra_provider_data" => [nil, { "secret" => "RAW-TRA-DATA" }],
      })
      user.versions.create!(event: "update", whodunnit:, object_changes: {
        "full_name" => %w[Old Mixed],
        "national_insurance_number" => [nil, "QQ654321C"],
      })
    end

    it "shows the other changes but none of the ignored values" do
      expect(titles).to contain_exactly("Full name changed to New Name", "Full name changed to Mixed")
      expect(subject.to_html).not_to match(/QQ123456C|QQ654321C|1990|RAW-TRA-DATA|national|birth|raw tra/i)
    end
  end

  context "when the only changes are ignored columns" do
    before do
      user.versions.create!(event: "update", whodunnit:, object_changes: { "date_of_birth" => [nil, "1990-01-02"] })
    end

    it { is_expected.to have_text("No changes have been made to this user") }
  end

  context "when the only changes are insignificant attributes" do
    before do
      user.versions.create!(event: "update", whodunnit:, object_changes: {
        "updated_from_tra_at" => [nil, "2025-01-01T10:00:00Z"],
        "significantly_updated_at" => ["2024-01-01T10:00:00Z", "2025-01-01T10:00:00Z"],
        "trn_lookup_status" => [nil, "Found"],
        "get_an_identity_id_synced_to_ecf" => [false, true],
        "notify_user_for_future_reg" => [false, true],
        "feature_flag_id" => [nil, SecureRandom.uuid],
      })
    end

    it { is_expected.to have_text("No changes have been made to this user") }
  end
end
