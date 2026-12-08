require "rails_helper"

RSpec.describe ApplicationJob, type: :job do
  let :simple_job do
    stub_const("SimpleJob", Class.new(ApplicationJob) do
      def perform
        user = User.first
        user.email = "#{SecureRandom.uuid}@example.com"
        user.save!
      end
    end)
  end

  describe "PaperTrail whodunnit in jobs", :versioning do
    before do
      create(:user)
      simple_job.perform_now
    end

    it "sets whodunnit to the job class name when no request whodunnit is set" do
      expect(PaperTrail::Version.last.whodunnit).to eq("Background job: SimpleJob")
    end

    it "records the whodunnit of the request that enqueued the job" do
      PaperTrail.request(whodunnit: "Admin 1") do
        simple_job.perform_later
      end

      perform_enqueued_jobs

      expect(PaperTrail::Version.last.whodunnit).to eq("Admin 1")
    end

    it "records the whodunnit of the request when performed inline" do
      PaperTrail.request(whodunnit: "Admin 2") do
        simple_job.perform_now
      end

      expect(PaperTrail::Version.last.whodunnit).to eq("Admin 2")
    end
  end
end
