class Folego::ForecastsController < Folego::BaseController
  def show
    @forecast = forecast
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("breadcrumbs.plan"), plan_path ], [ "Mês a mês", nil ] ]
  end
end
