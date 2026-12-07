# Follows the current month against the plan with real transactions: how
# much of each envelope is spent, where the day's pace says it will close,
# and what that does to the month's result. When the pace says the month
# will close worse than planned, `pace_advisor` proposes a readjustment.
class Folego::MonthTracker
  # Projections before this day of the month swing too much to act on.
  MIN_DAY_FOR_PACE = 5
  WARNING_TOLERANCE = 1.05

  Envelope = Data.define(:envelope, :budget, :spent, :expected_by_today, :projected, :state) do
    def remaining
      budget - spent
    end

    def tracked?
      state != :untracked
    end

    def spent_ratio
      budget.positive? ? (spent / budget).to_f : 0
    end
  end

  attr_reader :family, :today, :forecast

  def initialize(family, user: nil, today: Date.current, forecast: nil)
    @family = family
    @user = user
    @today = today
    @forecast = forecast || Folego::Forecast.new(family, from: today)
  end

  def month
    today.beginning_of_month
  end

  def elapsed_fraction
    today.day.to_d / today.end_of_month.day
  end

  def days_left
    (today.end_of_month - today).to_i + 1
  end

  def envelopes
    @envelopes ||= family.folego_spending_envelopes.active_in(month).includes(:category).order(monthly_amount: :desc).map do |envelope|
      build_envelope(envelope)
    end
  end

  def tracked_envelopes
    envelopes.select(&:tracked?)
  end

  def has_spending_data?
    tracked_envelopes.any? { |e| e.spent.nonzero? }
  end

  def planned_net
    forecast.current.net
  end

  # The month's result if every tracked envelope ends where its pace points.
  def projected_net
    overrun = tracked_envelopes.sum { |e| [ e.projected, e.budget ].max - e.budget }
    planned_net - overrun
  end

  # How much worse than planned the month is heading, when it is heading
  # below zero. Zero means no readjustment is needed.
  def shortfall
    return 0.to_d if projected_net >= 0 || projected_net >= planned_net

    [ planned_net - projected_net, -projected_net ].min
  end

  def needs_readjustment?
    shortfall.positive?
  end

  def variable_left
    envelopes.sum(&:remaining)
  end

  # What is left of the variable budget per remaining week, for the weekly
  # envelopes method.
  def weekly_limit
    weeks = (days_left / 7.0).ceil.clamp(1, 5)
    [ variable_left / weeks, 0 ].max.round(2)
  end

  def pace_advisor
    over = tracked_envelopes.select { |e| e.state == :over || e.state == :warning }
    context = "Ritmo do mês (dia #{today.day}): " + over.map { |e| "#{e.envelope.name} gasto #{e.spent.to_f.round(2)} de #{e.budget.to_f.round(2)}, projeção #{e.projected.to_f.round(2)}" }.join("; ") +
              ". Proponha um reajuste para o restante do mês: reduzir outro envelope, pausar uma assinatura ou adiar um avulso."
    Folego::AdjustmentAdvisor.new(family, user: user, forecast: forecast, gap: shortfall, source: "pace", context: context)
  end

  private
    attr_reader :user

    def build_envelope(envelope)
      budget = envelope.monthly_amount
      expected = (budget * elapsed_fraction).round(2)
      return Envelope.new(envelope:, budget:, spent: 0.to_d, expected_by_today: expected, projected: budget, state: :untracked) unless envelope.category_id

      spent = spent_by_category.fetch(envelope.category_id, 0).to_d
      projected = today.day >= MIN_DAY_FOR_PACE ? [ spent / elapsed_fraction, spent ].max.round(2) : [ spent, budget ].max
      state = if spent > budget then :over
      elsif projected > budget * WARNING_TOLERANCE then :warning
      else :ok
      end
      Envelope.new(envelope:, budget:, spent:, expected_by_today: expected, projected:, state:)
    end

    # Net spending of the month so far, per envelope category (its
    # subcategories roll up into it), from the accounts in scope.
    def spent_by_category
      @spent_by_category ||= begin
        roots = family.folego_spending_envelopes.active_in(month).where.not(category_id: nil).pluck(:category_id)
        children = family.categories.where(parent_id: roots).pluck(:id, :parent_id).to_h
        rows = Entry.where(account_id: accounts.select(:id), entryable_type: "Transaction", excluded: false)
                    .joins("INNER JOIN transactions ON transactions.id = entries.entryable_id")
                    .where(transactions: { kind: "standard", category_id: roots + children.keys })
                    .where(date: month..today)
                    .group("transactions.category_id")
                    .sum("entries.amount")
        rows.each_with_object(Hash.new(0)) { |(category_id, amount), sums| sums[children[category_id] || category_id] += amount }
      end
    end

    def accounts
      scope = user ? user.accessible_accounts : family.accounts.accessible_by_all_active_members
      scope.visible
    end
end
