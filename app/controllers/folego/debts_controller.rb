class Folego::DebtsController < Folego::BaseController
  def index
    @forecast = forecast
    @debts = Folego::Debt.for_family(Current.family)
    folego_crumbs("Dívidas")
  end

  def update
    debt = debts.find(params[:id])
    detail = Folego::DebtDetail.find_or_initialize_by(recurring_transaction: debt)
    if detail.update(debt_params)
      redirect_to folego_debts_path, notice: "#{debt.name} atualizada."
    else
      redirect_to folego_debts_path, alert: detail.errors.full_messages.to_sentence
    end
  end

  private
    def debts
      Current.family.recurring_transactions.where(status: "active", bill_type: "installment").includes(:recurrence_rules).order(amount: :desc)
    end

    def debt_params
      attrs = params.require(:debt).permit(:monthly_interest_rate, :outstanding_balance, :lender)
      attrs.to_h.to_h { |key, value| [ key, key == "lender" ? value.to_s.strip.presence : decimal_text(value.to_s.strip) ] }
    end

    # Accepts "1.234,56" as well as "1234.56".
    def decimal_text(value)
      return nil if value.blank?

      value.include?(",") ? value.delete(".").tr(",", ".") : value
    end
end
