class Folego::SpendingsController < Folego::BaseController
  def show
    @forecast = forecast
    @month = @forecast.current
    @insights = Folego::SpendingInsights.new(@forecast).call
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("breadcrumbs.plan"), plan_path ], [ "Para onde vai", nil ] ]
  end
end
