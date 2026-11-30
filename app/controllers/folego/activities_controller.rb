class Folego::ActivitiesController < Folego::BaseController
  def toggle
    activity = Current.family.folego_activities.find(params[:id])
    activity.toggle!
    redirect_back_or_to folego_journey_path
  end
end
