require "rails_helper"

RSpec.describe Admin::RecordHistoryComponent, :versioning, type: :component do
  subject { render_inline component_class.new(record: application) }

  let(:component_class) do
    stub_const("HiddenNotesHistoryComponent", Class.new(described_class) do
      def hidden_attributes
        %w[notes updated_at]
      end
    end)
  end
  let(:application) { create(:application) }

  before do
    PaperTrail.request.whodunnit = "Admin 1"
  end

  context "when a version only changes hidden attributes" do
    before { application.update!(notes: "A note") }

    it "does not show the version" do
      expect(subject).to have_text("No changes have been made to this application")
    end
  end

  context "when a version changes hidden and visible attributes" do
    before { application.update!(notes: "A note", training_status: :deferred) }

    it "shows only the visible changes" do
      expect(subject).to have_css(".moj-timeline__title", count: 1)
      expect(subject).to have_css(".moj-timeline__title", text: "Training status changed to deferred")
      expect(subject).not_to have_css(".moj-timeline__title", text: /notes/i)
    end
  end
end
