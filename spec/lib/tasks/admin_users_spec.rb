require "rails_helper"

RSpec.describe "Admin users tasks" do
  describe "admin_users:archive" do
    subject(:run_task) { Rake::Task["admin_users:archive"].invoke(csv_file_path, dry_run) }

    let(:admin_user_to_archive) { create(:admin) }
    let(:super_admin_user_to_archive) { create(:super_admin) }
    let(:admin_user_not_to_archive) { create(:admin) }
    let(:super_admin_user_not_to_archive) { create(:super_admin) }
    let(:csv_file_path) { csv_file.path }

    let(:csv_file) do
      tempfile <<~CSV
        #{admin_user_to_archive.email}
        #{super_admin_user_to_archive.email}
      CSV
    end

    before do
      admin_user_not_to_archive
      super_admin_user_not_to_archive
      csv_file
    end

    after do
      Rake::Task["admin_users:archive"].reenable
    end

    context "when dry run is false" do
      let(:dry_run) { "false" }

      it "archives the specified admin users" do
        run_task
        expect(admin_user_to_archive.reload.archived_at).to be_present
        expect(super_admin_user_to_archive.reload.archived_at).to be_present
      end

      it "does not archive admin users not specified in the CSV" do
        expect(admin_user_not_to_archive.reload.archived_at).to be_nil
        expect(super_admin_user_not_to_archive.reload.archived_at).to be_nil
      end
    end

    context "when dry run is true" do
      let(:dry_run) { nil }

      it "does not archive any admin users" do
        run_task
        expect(admin_user_to_archive.reload.archived_at).to be_nil
        expect(super_admin_user_to_archive.reload.archived_at).to be_nil
        expect(admin_user_not_to_archive.reload.archived_at).to be_nil
        expect(super_admin_user_not_to_archive.reload.archived_at).to be_nil
      end
    end
  end

  describe "admin_users:downgrade" do
    subject(:run_task) { Rake::Task["admin_users:downgrade"].invoke(csv_file_path, dry_run) }

    let(:super_admin_user_to_downgrade) { create(:super_admin) }
    let(:super_admin_user_not_to_downgrade) { create(:super_admin) }
    let(:admin_user_not_to_downgrade) { create(:admin) }
    let(:csv_file_path) { csv_file.path }

    let(:csv_file) do
      tempfile <<~CSV
        #{super_admin_user_to_downgrade.email}
        #{admin_user_not_to_downgrade.email}
      CSV
    end

    before do
      super_admin_user_not_to_downgrade
      admin_user_not_to_downgrade
      csv_file
      allow(Rails.logger).to receive(:info)
    end

    after do
      Rake::Task["admin_users:downgrade"].reenable
    end

    context "when dry run is false" do
      let(:dry_run) { "false" }

      it "downgrades the specified super admin users to admin users" do
        run_task
        expect(super_admin_user_to_downgrade.reload.super_admin).to be false
      end

      it "does not downgrade super admin users not specified in the CSV" do
        run_task
        expect(super_admin_user_not_to_downgrade.reload.super_admin).to be true
      end

      it "does not update admin users that are not super admins" do
        run_task
        expect(Rails.logger).not_to(
          have_received(:info).with(
            "Super admin user with email #{admin_user_not_to_downgrade.email} downgraded to admin.",
          ),
        )
      end
    end

    context "when dry run is true" do
      let(:dry_run) { nil }

      it "does not downgrade any super admin users" do
        run_task
        expect(super_admin_user_to_downgrade.reload.super_admin).to be true
        expect(super_admin_user_not_to_downgrade.reload.super_admin).to be true
        expect(admin_user_not_to_downgrade.reload.super_admin).to be false
      end
    end
  end
end
