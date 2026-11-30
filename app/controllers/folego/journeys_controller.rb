class Folego::JourneysController < Folego::BaseController
  def show
    @forecast = forecast
    @plan = plan
    @activities = Folego::WeeklyActivities.new(Current.family, user: Current.user, forecast: @forecast, tracker: tracker).ensure!
    @journey = Folego::Journey.new(Current.family, forecast: @forecast, activities: @activities)
    folego_crumbs("Jornada")
  end
end
