require "rails_helper"

RSpec.feature "User history", :no_js, :versioning, type: :feature do
  include Helpers::AdminLogin

  let(:admin) { create(:admin) }
  let(:super_admin) { create(:super_admin) }
  let(:user) { create(:user, full_name: "Original Name") }

  before do
    PaperTrail.request.whodunnit = "test user"
    user.update!(full_name: "Changed Name")
  end

  scenario "a super admin can view the history of a user" do
    sign_in_as_super_admin
    visit admin_user_path(user)

    within(".x-govuk-sub-navigation") do
      expect(page).to have_link("User details")
      expect(page).not_to have_link("All users")
      expect(page).not_to have_link("Duplicate users")
    end

    click_link "User history"

    expect(page).to have_css("h1", text: "User history")
    expect(page).to have_css("h2", text: "Full name changed to Changed Name")
    expect(page).to have_content("by test user")
    expect(page).to have_link("User details")
  end

  scenario "a regular admin cannot see or reach the history" do
    sign_in_as_admin
    visit admin_user_path(user)

    expect(page).to have_link("User details")
    expect(page).not_to have_link("User history")

    visit admin_users_history_path(user)

    expect(page).to have_current_path(sign_in_path)
  end

  scenario "the change TRN page has no sub navigation" do
    sign_in_as_super_admin
    visit admin_users_change_trn_path(user)

    expect(page).not_to have_css(".x-govuk-sub-navigation")
  end
end
