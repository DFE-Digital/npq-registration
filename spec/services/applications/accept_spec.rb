# frozen_string_literal: true

require "rails_helper"

RSpec.describe Applications::Accept, :with_default_schedules, type: :model do
  let(:cohort) { create(:cohort, :current, :without_funding_cap, :with_all_courses_for_provider, lead_provider:) }

  let(:params) do
    {
      application:,
    }
  end

  before { cohort }

  subject(:service) { described_class.new(params) }

  describe "#accept" do
    let(:trn) { rand(1_000_000..9_999_999).to_s }
    let(:user) { create(:user, :with_verified_trn) }
    let(:course_group) { create(:course_group, name: "leadership") }
    let(:course) { create(:course, :senior_leadership, course_group:) }
    let(:lead_provider) { create(:lead_provider) }
    let(:cohort_next) { create(:cohort, :next, :without_funding_cap, :with_all_courses_for_provider, lead_provider:) }

    let(:application) do
      create(
        :application,
        user:,
        course:,
        lead_provider:,
        cohort:,
      )
    end

    it "reloads application after action" do
      allow(service.application).to receive(:reload)
      service.accept
      expect(service.application).to have_received(:reload)
    end

    it "sends an email to the user" do
      expect(ApplicationAcceptedMailer).to send_mail(:application_accepted_mail)
        .with_params(to: user.email,
                     full_name: user.full_name,
                     provider_name: lead_provider.name,
                     course_name: course.name,
                     ecf_id: application.ecf_id)
      service.accept
    end

    context "when the user has no email address" do
      let(:user) { create(:user, :with_verified_trn, :email_reused) }

      it "does not send an email" do
        expect(ApplicationAcceptedMailer).not_to send_mail(:application_accepted_mail)
        service.accept
      end
    end

    context "when the user is archived" do
      let(:user) { create(:user, :with_verified_trn, :archived) }

      it "does not send an email" do
        expect(ApplicationAcceptedMailer).not_to send_mail(:application_accepted_mail)
        service.accept
      end
    end

    describe "validations" do
      it { is_expected.to validate_presence_of(:application).with_message("The entered '#/application' is missing from your request. Check details and try again.") }

      context "when the npq application is already accepted" do
        let(:application) { create(:application, :accepted) }

        it { is_expected.to have_error(:application, :has_already_been_accepted, "This NPQ application has already been accepted") }
      end

      context "when the npq application is rejected" do
        let(:application) { create(:application, :rejected) }

        it { is_expected.to have_error(:application, :cannot_change_from_rejected, "Once rejected an application cannot change state") }
      end

      context "when the existing data is invalid" do
        let(:application) { create(:application, cohort:, course:) }

        it "throws ActiveRecord::RecordInvalid" do
          application.lead_provider_id = nil
          expect { service.accept }.to raise_error(ActiveRecord::RecordInvalid)
        end
      end

      context "when a schedule cannot be found" do
        before { allow(CourseGroups::Leadership).to receive(:new).and_return(instance_double(CourseGroups::Leadership, schedule: nil)) }

        it { is_expected.to have_error(:schedule, :blank, "Schedule cannot be determined") }

        it "notifies sentry" do
          allow(Sentry).to receive(:capture_message)
          subject.valid?
          expect(Sentry).to have_received(:capture_message)
        end
      end
    end

    context "when user applies for EHCO but has accepted ASO" do
      let(:other_course_group) { create(:course_group, name: "ehco") }
      let(:course) { create(:course, :additional_support_offer, course_group: other_course_group) }
      let(:npq_ehco) { create(:course, :early_headship_coaching_offer, course_group: other_course_group) }

      let(:other_application) do
        create(
          :application,
          user:,
          course: npq_ehco,
          lead_provider:,
          cohort:,
        )
      end

      before do
        service.accept
      end

      context "and the applications are in the same cohort" do
        it "does not accept the EHCO application" do
          expect {
            described_class.new(application: other_application).accept
          }.not_to(change { other_application.reload.lead_provider_approval_status })
        end
      end

      context "and the applications are in different cohorts" do
        let(:other_application) do
          create(
            :application,
            user:,
            course: npq_ehco,
            lead_provider:,
            cohort: cohort_next,
          )
        end

        it "accepts the EHCO application" do
          expect {
            described_class.new(application: other_application).accept
          }.to(change { other_application.reload.lead_provider_approval_status }.to("accepted"))
        end
      end
    end

    context "when user has applied for the same course with another provider" do
      let(:other_lead_provider) { create(:lead_provider) }

      let(:other_application) do
        create(:application,
               user:,
               course:,
               lead_provider: other_lead_provider,
               cohort:)
      end

      before do
        application.save!
        other_application.save!
      end

      it "rejects other_application" do
        service.accept
        expect(application.reload.lead_provider_approval_status).to eql("accepted")
        expect(application.reload.accepted_at).to be_within(1.minute).of(Time.zone.now)
        expect(service.application).to be_active_training_status

        other_application.reload
        expect(other_application.lead_provider_approval_status).to eql("rejected")
        expect(other_application.reason_for_rejection).to eql(Application.reason_for_rejections[:other_application_in_this_cohort_accepted])
      end
    end

    context "when accepting an application for a course that has already been accepted by another provider" do
      let(:other_lead_provider) { create(:lead_provider) }

      context "when the other npq applicaton belongs to the same participant" do
        let(:other_application) do
          create(:application,
                 user:,
                 course:,
                 lead_provider: other_lead_provider,
                 cohort:)
        end

        let(:params) do
          {
            application: other_application,
          }
        end

        before do
          application.update!(lead_provider_approval_status: "accepted")
        end

        context "when both applications are in the same cohort" do
          it "does not allow 2 applications with same course and cohort to be accepted" do
            expect {
              service.accept
            }.not_to(change { other_application.reload.lead_provider_approval_status })
          end

          it "attaches errors to the object" do
            service.accept
            expect(service).to have_error(:application, :has_another_accepted_application, "The participant has already had an application accepted for this course.")
          end
        end

        context "when the applications are in different cohorts" do
          let(:other_application) do
            create(:application,
                   user:,
                   course:,
                   lead_provider: other_lead_provider,
                   cohort: cohort_next)
          end

          it "allows both applications to be accepted" do
            expect { service.accept }.to change { other_application.reload.lead_provider_approval_status }.to("accepted")
          end
        end

        context "when one of the applications is withdrawn" do
          let(:application) do
            create(
              :application,
              :withdrawn,
              user:,
              course:,
              lead_provider:,
              cohort:,
            )
          end

          it "allows the other application to be accepted" do
            expect { service.accept }.to change { other_application.reload.lead_provider_approval_status }.to("accepted")
          end
        end
      end

      context "when the other NPQ applicaton belongs to a different user but with the same teacher profile TRN" do
        let(:another_user) { create(:user, :with_verified_trn, trn: user.trn) }

        let(:other_application) do
          create(:application,
                 user: another_user,
                 course:,
                 lead_provider: other_lead_provider,
                 cohort:)
        end

        let(:params) do
          {
            application: other_application,
          }
        end

        before { application.update!(lead_provider_approval_status: "accepted") }

        context "when both applications are in the same cohort" do
          it "does not allow 2 applications with same course and cohort to be accepted" do
            expect {
              service.accept
            }.not_to(change { other_application.reload.lead_provider_approval_status })
          end

          it "attaches errors to the object" do
            service.accept
            expect(service).to have_error(:application, :has_another_accepted_application, "The participant has already had an application accepted for this course.")
          end

          context "when the different user has an unverified TRN" do
            let(:another_user) { create(:user, trn: user.trn) }

            it "allows both applications to be accepted" do
              expect { service.accept }.to change { other_application.reload.lead_provider_approval_status }.to("accepted")
            end
          end

          context "when both users have a blank TRN" do
            let(:trn) { nil }
            let(:user) { create(:user, trn: nil) }
            let(:another_user) { create(:user, trn: nil) }

            it "allows both applications to be accepted" do
              expect { service.accept }.to change { other_application.reload.lead_provider_approval_status }.to("accepted")
            end
          end
        end

        context "when the applications are in different cohorts" do
          let(:other_application) do
            create(:application,
                   user: another_user,
                   course:,
                   lead_provider: other_lead_provider,
                   cohort: cohort_next)
          end

          it "allows both applications to be accepted" do
            expect { service.accept }.to change { other_application.reload.lead_provider_approval_status }.to("accepted")
          end
        end

        context "when one of the applications is withdrawn" do
          let(:application) do
            create(
              :application,
              :withdrawn,
              user:,
              course:,
              lead_provider:,
              cohort:,
            )
          end

          it "allows the other application to be accepted" do
            expect { service.accept }.to change { other_application.reload.lead_provider_approval_status }.to("accepted")
          end
        end
      end
    end

    context "when user has applied for different course" do
      let(:other_lead_provider) { create(:lead_provider) }
      let(:other_course) { create(:course, :early_years_leadership) }

      let(:other_application) do
        create(:application,
               user:,
               course: other_course,
               lead_provider: other_lead_provider,
               cohort:)
      end

      before do
        application.save!
        other_application.save!
      end

      it "does not reject the other course" do
        service.accept
        expect(application.reload.lead_provider_approval_status).to eql("accepted")
        expect(application.reload.accepted_at).to be_within(1.minute).of(Time.zone.now)
        expect(service.application).to be_active_training_status
        expect(other_application.reload.lead_provider_approval_status).to eql("pending")
      end
    end

    context "when application has already been rejected" do
      before do
        application.lead_provider_approval_status = "rejected"
        application.save!
      end

      it "cannot then be accepted" do
        service.accept
        expect(application.reload).to be_rejected_lead_provider_approval_status
        expect(service).to have_error(:application, :cannot_change_from_rejected, "Once rejected an application cannot change state")
      end
    end

    context "when applying for 2022" do
      let!(:application) do
        create(:application,
               user:,
               course:,
               lead_provider:,
               cohort: cohort_next)
      end

      context "when there is a previous cohort pending application" do
        let!(:previous_application) do
          create(:application,
                 user:,
                 course:,
                 lead_provider:,
                 cohort:)
        end

        it "does not affect 2021 application" do
          expect {
            service.accept
          }.to change { application.reload.lead_provider_approval_status }
           .and(not_change { previous_application.reload.lead_provider_approval_status })
        end
      end
    end

    describe "when the cohort is capped" do
      let(:cohort) { create(:cohort, :current, :with_funding_cap, :with_all_courses_for_provider, lead_provider:) }

      before do
        application.update!(eligible_for_funding: true)
      end

      context "when funded_place is true" do
        let(:params) { { application:, funded_place: true } }

        it "sets the funded place to true" do
          service.accept

          expect(application.reload.funded_place).to be_truthy
        end

        it "does not set funded place if eligible for funding is false" do
          application.update!(eligible_for_funding: false)
          expect(service).to have_error(:application, :not_eligible_for_funded_place, "The participant is not eligible for funding, so '#/funded_place' cannot be set to true.")
        end
      end

      context "when funded_place is false" do
        let(:params) { { application:, funded_place: false } }

        it "sets the funded place to false" do
          service.accept

          expect(application.reload.funded_place).to be_falsey
        end
      end

      context "when funded_place is nil" do
        let(:params) { { application:, funded_place: nil } }

        it "returns funded_place is required error" do
          service.accept
          expect(service).to have_error(:funded_place, :inclusion, "Set '#/funded_place' to true or false.")
        end
      end

      context "when funded_place is a string" do
        context "when funded_place is `true`" do
          let(:params) { { application:, funded_place: "true" } }

          it "returns funded_place is required error" do
            service.accept
            expect(service).to have_error(:funded_place, :inclusion, "Set '#/funded_place' to true or false.")
          end
        end

        context "when funded_place is `false`" do
          let(:params) { { application:, funded_place: "false" } }

          it "returns funded_place is required error" do
            service.accept
            expect(service).to have_error(:funded_place, :inclusion, "Set '#/funded_place' to true or false.")
          end
        end

        context "when funded_place is `null`" do
          let(:params) { { application:, funded_place: "null" } }

          it "returns funded_place is required error" do
            service.accept
            expect(service).to have_error(:funded_place, :inclusion, "Set '#/funded_place' to true or false.")
          end
        end

        context "when funded_place is an empty string" do
          let(:params) { { application:, funded_place: "" } }

          it "returns funded_place is required error" do
            service.accept
            expect(service).to have_error(:funded_place, :inclusion, "Set '#/funded_place' to true or false.")
          end
        end
      end
    end

    describe "when the cohort is funded" do
      it "does not validate funded_place" do
        service.accept
        expect(service.errors.messages_for(:funded_place)).to be_empty
      end
    end

    describe "when the cohort is unfunded" do
      context "when funded_place is true" do
        let(:cohort) { create(:cohort, :current, :unfunded, :with_all_courses_for_provider, lead_provider:) }
        let(:params) { { application:, funded_place: true } }

        it "returns an error" do
          service.accept
          expect(service).to have_error(:funded_place, :cannot_be_funded_for_unfunded_cohort, "The '#/funded_place' field should be false for unfunded cohorts.")
        end
      end
    end

    describe "changing schedule on accept" do
      let(:course_group) { create(:course_group, name: "leadership") }
      let(:course) { create(:course, :senior_leadership, course_group:) }

      let(:application) do
        create(
          :application,
          :pending,
          user:,
          course:,
          lead_provider:,
          cohort:,
        )
      end

      let(:params) { { application:, schedule_identifier: new_schedule.identifier } }

      context "when changing to correct schedule" do
        let!(:new_schedule) { create(:schedule, :npq_leadership_spring, course_group:, cohort:) }

        it "changes schedule successfully" do
          expect(ApplicationState.count).to be(0)
          expect(service.application.lead_provider_approval_status).to eql("pending")

          expect(service.accept).to be_truthy
          expect(service.application.lead_provider_approval_status).to eql("accepted")
          expect(service.application).to be_active_training_status
          expect(service.application.schedule).to eql(new_schedule)
          expect(service.application.accepted_at).to be_within(1.minute).of(Time.zone.now)

          application_state = ApplicationState.first
          expect(application_state.lead_provider).to eql(lead_provider)
          expect(application_state.application).to eql(application)
          expect(application_state).to be_active_state
        end
      end

      context "when changing to a schedule that's not correct for the application course" do
        let!(:new_schedule) { create(:schedule, :npq_ehco_november, cohort:) }

        it "returns validation error" do
          expect(service.accept).to be_falsey
          expect(service.application.schedule).not_to eql(new_schedule)
          expect(service).to have_error(:schedule_identifier, :invalid_for_course, "The selected schedule is not valid for the course")
          expect(service).to have_error_count(1)
        end
      end

      context "when a new schedule is not found given a wrong identifier" do
        let(:params) { { application:, schedule_identifier: "any-schedule" } }

        it "returns validation error" do
          expect(service.accept).to be_falsey
          expect(service).to have_error(:schedule_identifier, :not_found, "The selected schedule cannot be found in the application cohort")
          expect(service).to have_error_count(1)
        end
      end
    end

    describe "allocating a TRN" do
      before do
        allow(TeachingRecordSystem::AllocateTrnJob).to receive(:perform_later)
      end

      context "with a user who already has a TRN" do
        let(:user) { create(:user, :with_verified_trn, :with_teacher_auth) }

        it "does not activating the users TRN request" do
          service.accept

          expect(TeachingRecordSystem::AllocateTrnJob)
            .not_to have_received(:perform_later)
        end
      end

      context "with a user who does not have a TRN and is a TeacherAuth user" do
        let :user do
          create(:user, :without_trn, :with_teacher_auth, :with_fresh_refresh_token)
        end

        it "schedules activating the users TRN request" do
          service.accept

          expect(TeachingRecordSystem::AllocateTrnJob)
            .to have_received(:perform_later)
        end
      end

      context "with a user who does not have a TRN and not a TeacherAuth user" do
        let(:user) { create(:user, :without_trn, :with_get_an_identity_id) }

        it "schedules activating the users TRN request" do
          service.accept

          expect(TeachingRecordSystem::AllocateTrnJob)
            .not_to have_received(:perform_later)
        end
      end
    end
  end
end
