# Builds the week's activities for the journey from the plan's state and the
# chosen method: what is missing (import a statement, fill a debt's rate),
# what is pending (an adjustment to decide) and one challenge for the week.
# Idempotent per week; activities whose condition is met tick themselves off.
class Folego::WeeklyActivities
  MAX = 5

  Spec = Data.define(:key, :title, :body, :href, :done)

  include Rails.application.routes.url_helpers

  def initialize(family, user: nil, week_start: Folego::Activity.week_start_for, forecast: Folego::Forecast.new(family), tracker: nil)
    @family = family
    @user = user
    @week_start = week_start
    @forecast = forecast
    @tracker = tracker || Folego::MonthTracker.new(family, user: user, forecast: forecast)
    @plan = Folego::Plan.for(family)
  end

  def ensure!
    existing = family.folego_activities.for_week(week_start).index_by(&:key)
    specs.each do |spec|
      activity = existing[spec.key]
      if activity
        activity.update!(done_at: Time.current) if spec.done && !activity.done?
      elsif existing.size < MAX
        existing[spec.key] = family.folego_activities.create!(week_start: week_start, key: spec.key, title: spec.title, body: spec.body,
                                                              href: spec.href, done_at: spec.done ? Time.current : nil)
      end
    end
    family.folego_activities.for_week(week_start).to_a
  rescue ActiveRecord::RecordNotUnique
    family.folego_activities.for_week(week_start).to_a
  end

  def specs
    [ import_plan, choose_method, import_statement, decide_adjustments, debt_details, challenge ].compact
  end

  private
    attr_reader :family, :user, :week_start, :forecast, :tracker, :plan

    def import_plan
      return nil unless forecast.empty?

      Spec.new("import_plan", "Importar a sua planilha", "A IA monta o plano a partir dela; você confere antes de salvar.",
               new_folego_spreadsheet_import_path, false)
    end

    def choose_method
      return nil if forecast.empty?

      Spec.new("choose_method", "Escolher um método", "Envelopes semanais, corte direcionado ou atacar a dívida mais cara.",
               folego_plan_method_path, plan.method_key.present?)
    end

    def import_statement
      return nil if forecast.empty?

      recent = Entry.where(account_id: accounts.select(:id)).where(date: (week_start - 7)..Date.current).exists?
      Spec.new("import_statement", "Importar o extrato da semana", "Sem os gastos reais o app só enxerga o planejado.",
               new_import_path, recent)
    end

    def decide_adjustments
      pending = family.folego_adjustments.proposed.count
      return nil unless pending.positive? && forecast.gap.positive?

      Spec.new("decide_adjustments", "Decidir #{pending} #{pending == 1 ? 'ajuste sugerido' : 'ajustes sugeridos'}",
               "Aplique o que fizer sentido; o resto pode dispensar.", folego_forecast_path(anchor: "ajustes"), false)
    end

    def debt_details
      debt = family.recurring_transactions.where(status: "active", bill_type: "installment").order(amount: :desc).find do |rt|
        detail = Folego::DebtDetail.find_by(recurring_transaction: rt)
        detail.nil? || detail.outstanding_balance.nil?
      end
      return nil unless debt

      Spec.new("debt_balance:#{debt.id}", "Pedir o saldo devedor de #{debt.name}",
               "Com o saldo e os juros, o app calcula quanto antecipar economiza.", folego_debts_path, false)
    end

    def challenge
      return nil if forecast.empty?

      case plan.method_key
      when "weekly_envelopes"
        Spec.new("challenge", "Desafio: ficar dentro de #{money(tracker.weekly_limit)} esta semana",
                 "É o que sobra do dia a dia por semana até o fim do mês.", folego_tracking_path, false)
      when "debt_attack"
        Spec.new("challenge", "Desafio: uma semana sem compra parcelada", "Toda parcela nova adia o fim das dívidas.", folego_debts_path, false)
      else
        biggest = tracker.envelopes.max_by(&:budget)
        return nil unless biggest

        weekly = (biggest.budget * 0.9 / Folego::Methods::WEEKS_PER_MONTH)
        Spec.new("challenge", "Desafio: #{biggest.envelope.name} até #{money(weekly)} esta semana",
                 "10% abaixo do ritmo normal. Se der certo, vira o novo valor do envelope.", folego_tracking_path, false)
      end
    end

    def accounts
      user ? user.accessible_accounts : family.accounts.accessible_by_all_active_members
    end

    def money(amount)
      Folego::Money.format(amount, forecast.currency)
    end
end
