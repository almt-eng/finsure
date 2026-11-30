class Folego::ForecastsController < Folego::BaseController
  def show
    @forecast = forecast
    @plan = plan
    @adjustments = Current.family.folego_adjustments.visible.includes(:target).to_a
    @versions = Current.family.folego_plan_versions.recent.limit(5)
    folego_crumbs("Mês a mês")
  end
end
