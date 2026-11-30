class Folego::SpendingsController < Folego::BaseController
  def show
    @forecast = forecast
    @month = @forecast.current
    @insights = Folego::SpendingInsights.new(@forecast).call
    @tracker = tracker
    folego_crumbs("Para onde vai")
  end
end
