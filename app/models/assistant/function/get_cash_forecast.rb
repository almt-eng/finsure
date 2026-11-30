# Fôlego (fork-only): the month-by-month plan, so the assistant (and MCP
# clients) can answer "does this month close in the black?" with the same
# numbers as the planner screens.
class Assistant::Function::GetCashForecast < Assistant::Function
  class << self
    def name
      "get_cash_forecast"
    end

    def description
      <<~INSTRUCTIONS
        Get the family's monthly plan (Fôlego planner): for each of the next months, planned income, planned
        expenses by group (bills, variable spending envelopes, debts, one-offs) and the month's result, plus what is
        missing to close the current month ("gap"), the first month that closes positive, the chosen method, the
        adjustments proposed or applied, and how the current month is tracking against real spending.
        Use it for "will this month close in the black?", "when does my deficit end?", "what can I cut?".
      INSTRUCTIONS
    end
  end

  def strict_mode?
    false
  end

  def params_schema
    build_schema(
      properties: {
        months: { type: "integer", minimum: 1, maximum: 12, description: "How many months to return (default 6)." }
      }
    )
  end

  def call(params = {})
    family = user.family
    count = (Integer(params["months"].to_s, exception: false) || 6).clamp(1, 12)
    forecast = Folego::Forecast.new(family, months: 12)
    return { error: "No plan yet", hint: "Suggest importing the planning spreadsheet under Plan → Importar planilha." } if forecast.empty?

    tracker = Folego::MonthTracker.new(family, user: user, forecast: forecast)
    plan = Folego::Plan.for(family)

    {
      currency: family.currency,
      gap_current_month: forecast.gap.to_f,
      first_positive_month: forecast.first_positive_month&.iso8601,
      method: plan.method_key,
      months: forecast.months.first(count).map { |m|
        {
          month: m.month.strftime("%Y-%m"), income: m.income.to_f, expenses: m.expenses.to_f, net: m.net.to_f,
          cumulative: m.cumulative.to_f, ending: m.ending_names,
          groups: m.expense_groups.map { |g| { name: g.name, total: g.total.to_f } }
        }
      },
      tracking: {
        projected_net: tracker.projected_net.to_f,
        needs_readjustment: tracker.needs_readjustment?,
        envelopes: tracker.tracked_envelopes.map { |e| { name: e.envelope.name, budget: e.budget.to_f, spent: e.spent.to_f, projected: e.projected.to_f, state: e.state } }
      },
      adjustments: family.folego_adjustments.visible.map { |a| { title: a.title, status: a.status, monthly_impact: a.monthly_impact.to_f, rationale: a.rationale } }
    }
  end
end
