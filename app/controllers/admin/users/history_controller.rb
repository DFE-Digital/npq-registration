# frozen_string_literal: true

module Admin::Users
  class HistoryController < AdminController
    before_action :require_super_admin, :set_user

  private

    def set_user
      @user = User.find(params[:id])
    end
  end
end
