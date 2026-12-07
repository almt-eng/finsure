class Folego::AdjustmentsController < Folego::BaseController
  before_action :set_adjustment, only: %i[apply undo dismiss]

  def generate
    source = params[:source] == "pace" ? "pace" : "ai"
    plan.update!(adjustments_status: "processing", adjustments_error: nil)
    Folego::ProposeAdjustmentsJob.perform_later(Current.family, user: Current.user, source: source)
    redirect_back_or_to folego_forecast_path(anchor: "ajustes"), notice: "A IA está montando os ajustes. Leva alguns segundos."
  end

  def apply
    @adjustment.apply!
    redirect_back_or_to folego_forecast_path(anchor: "ajustes"), notice: "Ajuste aplicado: #{@adjustment.title}. O plano foi para a versão #{plan.reload.version}."
  rescue Folego::Adjustment::NotApplicable, ActiveRecord::RecordInvalid => e
    redirect_back_or_to folego_forecast_path(anchor: "ajustes"), alert: e.message
  end

  def undo
    @adjustment.undo!
    redirect_back_or_to folego_forecast_path(anchor: "ajustes"), notice: "Ajuste desfeito."
  rescue Folego::Adjustment::NotApplicable, ActiveRecord::RecordInvalid => e
    redirect_back_or_to folego_forecast_path(anchor: "ajustes"), alert: e.message
  end

  def dismiss
    @adjustment.dismiss!
    redirect_back_or_to folego_forecast_path(anchor: "ajustes"), notice: "Ajuste dispensado."
  end

  private
    def set_adjustment
      @adjustment = Current.family.folego_adjustments.find(params[:id])
    end
end
