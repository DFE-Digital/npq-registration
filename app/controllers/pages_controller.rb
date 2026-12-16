class PagesController < PublicPagesController
  def show
    if params[:page] == "closed_registration_exception" && !Feature.registration_closed?(current_user)
      return redirect_to root_path
    end

    respond_to do |format|
      format.html { render template: "pages/#{params[:page]}" }
    end
  rescue ActionView::MissingTemplate
    raise ActionController::RoutingError, "Not Found"
  end
end
