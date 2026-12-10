require "rails_helper"

RSpec.describe Admin::Users::HistoryController, type: :request do
  include Helpers::RequestAdminLogin

  describe "GET /admin/users/:id/history" do
    subject do
      get admin_users_history_path(user_id)
      response
    end

    let(:user) { create(:user) }
    let(:user_id) { user.id }

    context "when signed in as a super admin" do
      before { sign_in_as_admin(super_admin: true) }

      it { is_expected.to have_http_status(:ok) }

      context "when the user cannot be found", :exceptions_app do
        let(:user_id) { -1 }

        it { is_expected.to have_http_status(:not_found) }
      end
    end

    context "when signed in as an admin" do
      before { sign_in_as_admin }

      it { is_expected.to redirect_to(sign_in_path) }
    end

    context "when not signed in" do
      it { is_expected.to redirect_to(sign_in_path) }
    end
  end
end
