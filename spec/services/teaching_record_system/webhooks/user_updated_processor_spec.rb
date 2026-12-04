require "rails_helper"

RSpec.describe TeachingRecordSystem::Webhooks::UserUpdatedProcessor do
  describe ".call" do
    subject { described_class.call(webhook_message:) }

    let(:user) { create(:user, :with_teacher_auth) }
    let(:new_trn) { "2345678" }
    let(:new_email) { "new@example.com" }

    let(:webhook_message) do
      create(
        :trs_user_updated_webhook_message,
        user_uid: user.uid,
        user_email: new_email,
        user_trn: new_trn,
      )
    end

    it "updates the user's email address" do
      subject
      expect(user.reload.email).to eq(new_email)
    end

    it "updates the user's TRN" do
      subject
      expect(user.reload).to have_attributes(
        trn: new_trn,
        trn_verified: true,
        trn_auto_verified: true,
      )
    end

    it "marks the webhook message as processed" do
      expect { subject }.to change(webhook_message, :status).from("pending").to("processed")
    end

    it_behaves_like "it locks whilst processing the webhook"

    context "when the stored user had no email and email_reused_at set" do
      let(:user) { create(:user, :email_reused, :with_teacher_auth) }

      it "sets the email" do
        subject
        expect(user.reload.email).to eq(new_email)
      end

      it "clears the email_reused_at" do
        subject
        expect(user.reload.email_reused_at).to be_nil
      end
    end

    context "when the user has a refresh token" do
      let(:user) { create(:user, :with_teacher_auth, :with_refresh_token) }

      it "destroys the user's refresh token" do
        subject
        expect(user.refresh_token).to be_nil
      end
    end

    context "when the TRN is blank" do
      let(:trn) { "1234567" }
      let(:user) { create(:user, :with_teacher_auth, :with_verified_trn, trn:) }
      let(:new_trn) { nil }

      it "does not blank the user's TRN" do
        subject
        expect(user.reload.trn).to eq(trn)
      end
    end

    context "when the new TRN is the same as the existing TRN" do
      let(:trn) { "1234567" }
      let(:user) { create(:user, :with_teacher_auth, trn:) }
      let(:new_trn) { "1234567" }

      it "updates the verified_trn fields" do
        subject
        expect(user.reload).to have_attributes(
          trn_verified: true,
          trn_auto_verified: true,
        )
      end
    end

    context "when there are other users with the same verified TRN" do
      let(:other_user) { create(:user, :with_get_an_identity_id, :with_verified_trn, trn: new_trn, created_at: 1.day.ago) }
      let(:more_recent_other_user) { create(:user, :with_teacher_auth, :with_verified_trn, trn: new_trn) }
      let(:application) { create(:application, :accepted, user: user) }
      let(:application_for_other_user) { create(:application, :accepted, user: other_user) }
      let(:application_for_more_recent_other_user) { create(:application, :accepted, user: more_recent_other_user) }

      before do
        application
        application_for_other_user
        application_for_more_recent_other_user
        create(:user, :archived, :with_get_an_identity_id, :with_verified_trn, trn: new_trn)
      end

      it "merges the other users into the most created user" do
        subject
        expect(user.reload).to be_archived
        expect(other_user.reload).to be_archived
        expect(application.reload.user).to eq more_recent_other_user
        expect(application_for_other_user.reload.user).to eq more_recent_other_user
        expect(more_recent_other_user.participant_id_changes.find_by(from_participant_id: other_user.ecf_id)).to have_attributes(to_participant_id: more_recent_other_user.ecf_id)
        expect(more_recent_other_user.participant_id_changes.find_by(from_participant_id: user.ecf_id)).to have_attributes(to_participant_id: more_recent_other_user.ecf_id)
      end
    end

    context "when there is a user with email_reused_at set and the same verified TRN and applications" do
      let(:email_reused_user) { create(:user, :with_get_an_identity_id, :with_verified_trn, :email_reused, trn: new_trn, created_at: 1.minute.from_now) }
      let(:application) { create(:application, :accepted, user: email_reused_user) }

      before { application }

      it "moves the applications to this user" do
        subject
        expect(application.reload.user).to eq user
      end

      it "creates a participant ID change from the email-reused user to this user" do
        subject
        expect(user.participant_id_changes.first).to have_attributes(from_participant_id: email_reused_user.ecf_id, to_participant_id: user.ecf_id)
      end

      it "archives the email-reused user" do
        subject
        expect(email_reused_user.reload).to be_archived
      end

      it "does not archive this user" do
        subject
        expect(user.reload).not_to be_archived
      end
    end

    context "when there is an archived user with the same verified TRN and applications" do
      let(:archived_user) { create(:user, :archived, :with_get_an_identity_id, :with_verified_trn, trn: new_trn, created_at: 1.minute.from_now) }
      let(:application) { create(:application, :accepted, user: archived_user) }

      before { application }

      it "does not move the applications to this user" do
        subject
        expect(application.reload.user).to eq archived_user
      end

      it "does not create a participant ID change" do
        subject
        expect(user.participant_id_changes).to be_empty
      end
    end

    context "when there is no connected person" do
      let(:webhook_message) do
        create(
          :trs_user_updated_webhook_message,
          :no_connected_person,
          user_uid: user.uid,
          user_email: new_email,
        )
      end

      it "updates the user's email address" do
        subject
        expect(user.reload.email).to eq(new_email)
      end

      context "when the user has a refresh token" do
        let(:user) { create(:user, :with_teacher_auth, :with_refresh_token) }

        it "does not destroy the user's refresh token" do
          subject
          expect(user.refresh_token).not_to be_nil
        end
      end
    end

    context "when the message format is incorrect" do
      let(:webhook_message) { create(:trs_user_updated_webhook_message, user_uid: user.uid, user_trn: user.trn, message:) }

      let(:message) do
        {
          "wrongTopLevelElement" => {
            "subject" => user.uid,
            "emailAddress" => new_email,
          },
          "connectedPerson" => nil,
        }
      end

      it "marks the webhook message as failed" do
        subject
        expect(webhook_message.reload).to have_attributes(
          status: "failed",
          status_comment: "Invalid message format",
        )
      end
    end

    context "when the user cannot be found" do
      let(:webhook_message) { create(:trs_user_updated_webhook_message, user_uid: user_uid, user_trn: user.trn) }
      let(:user_uid) { "nonexistent-uid" }

      it "marks the webhook message as nomatch" do
        subject
        expect(webhook_message.reload).to have_attributes(
          status: "nomatch",
        )
      end
    end

    context "when the user UID is blank" do
      let(:webhook_message) { create(:trs_user_updated_webhook_message, user_uid: nil, user_email: new_email, user_trn: new_trn) }
      let(:user_without_uid) { create(:user, uid: nil, email: "old@example.com", trn: "1234567") }

      before { user_without_uid }

      it "marks the webhook message as nomatch" do
        expect { subject }.to change(webhook_message, :status).from("pending").to("nomatch")
      end

      it "does not update an existing user without UID" do
        expect { subject }.not_to(change { user_without_uid.reload.attributes })
      end
    end
  end
end
