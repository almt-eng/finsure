class Folego::BaseController < ApplicationController
  before_action :require_preview_features!

  private
    def forecast
      @forecast ||= Folego::Forecast.new(Current.family)
    end
end
