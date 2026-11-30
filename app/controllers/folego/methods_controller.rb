class Folego::MethodsController < Folego::BaseController
  def show
    @forecast = forecast
    @plan = plan
    @methods = Folego::Methods.new(Current.family, forecast: @forecast)
    folego_crumbs("Métodos")
  end

  def update
    key = params.require(:method_key).to_s
    plan.choose_method!(key)
    redirect_to folego_journey_path, notice: "Método escolhido: #{Folego::Methods::TITLES[key]}. As atividades da semana foram atualizadas."
  rescue ArgumentError, ActionController::ParameterMissing
    redirect_to folego_plan_method_path, alert: "Esse método não está disponível agora."
  end
end
