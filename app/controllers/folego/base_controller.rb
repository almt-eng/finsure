class Folego::BaseController < ApplicationController
  before_action :require_preview_features!

  private
    def forecast
      @forecast ||= Folego::Forecast.new(Current.family)
    end

    def plan
      @plan ||= Folego::Plan.for(Current.family)
    end

    def tracker
      @tracker ||= Folego::MonthTracker.new(Current.family, user: Current.user, forecast: forecast)
    end

    def folego_crumbs(title)
      @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("breadcrumbs.plan"), plan_path ], [ title, nil ] ]
    end
end
