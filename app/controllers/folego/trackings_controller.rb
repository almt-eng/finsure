class Folego::TrackingsController < Folego::BaseController
  def show
    @forecast = forecast
    @tracker = tracker
    @plan = plan
    @pace_adjustments = Current.family.folego_adjustments.proposed.where(source: "pace").includes(:target).to_a
    folego_crumbs("Acompanhar")
  end
end
