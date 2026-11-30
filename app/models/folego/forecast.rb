# Month-by-month projection of what comes in and goes out, in the shape of
# the user's own planning spreadsheet. Sources:
#   - active recurring series (bills, subscriptions, installments, income),
#     expanded with the series' own schedule so installments stop when they end;
#   - Fôlego spending envelopes (variable costs);
#   - Fôlego planned one-off entries.
# All amounts are positive; direction comes from the group.
class Folego::Forecast
  SERIES_TYPES = %w[bill subscription installment income].freeze

  Line = Data.define(:name, :amount, :ending)
  Group = Data.define(:key, :name, :total, :lines)
  Month = Data.define(:month, :income, :expenses, :net, :cumulative, :groups, :ending_names) do
    def positive?
      net >= 0
    end

    def expense_groups
      groups.reject { |group| group.key == "income" }
    end
  end

  GROUP_ORDER = %w[income bills variable debts one_off].freeze

  attr_reader :family, :from, :count

  def initialize(family, from: Date.current, months: 12)
    @family = family
    @from = from.to_date.beginning_of_month
    @count = months
  end

  def months
    @months ||= build_months
  end

  def current
    months.first
  end

  def gap
    current.net.negative? ? -current.net : 0
  end

  def first_positive_month
    months.find(&:positive?)&.month
  end

  def empty?
    series.empty? && envelopes.empty? && planned_entries.empty?
  end

  def currency
    family.currency
  end

  private
    def build_months
      cumulative = 0
      (0...count).map do |offset|
        first = from >> offset
        groups = groups_for(first)
        income = groups.select { |g| g.key == "income" }.sum(&:total)
        expenses = groups.reject { |g| g.key == "income" }.sum(&:total)
        net = income - expenses
        cumulative += net
        Month.new(
          month: first,
          income: income,
          expenses: expenses,
          net: net,
          cumulative: cumulative,
          groups: groups,
          ending_names: groups.flat_map(&:lines).select(&:ending).map(&:name)
        )
      end
    end

    def groups_for(first)
      buckets = Hash.new { |hash, key| hash[key] = [] }

      series.each do |rt|
        occurrences = occurrences_in(rt, first)
        next if occurrences.zero?

        buckets[group_key_for(rt)] << Line.new(
          name: rt.name.presence || rt.merchant&.name || "Sem nome",
          amount: rt.amount.abs * occurrences,
          ending: ending_in?(rt, first)
        )
      end

      envelopes.each do |envelope|
        next unless envelope.active_in?(first)

        buckets[[ "variable", "Gastos variáveis" ]] << Line.new(
          name: envelope.name,
          amount: envelope.monthly_amount,
          ending: envelope.ends_on.present? && envelope.ends_on.beginning_of_month == first
        )
      end

      planned_entries.select { |entry| entry.month == first }.each do |entry|
        key = entry.income? ? [ "income", "Entradas" ] : [ "one_off", "Avulsos" ]
        buckets[key] << Line.new(name: entry.name, amount: entry.amount, ending: false)
      end

      buckets.map { |(key, name), lines|
        Group.new(key: key, name: name, total: lines.sum(&:amount), lines: lines.sort_by { |l| -l.amount })
      }.sort_by { |group| [ GROUP_ORDER.index(group.key.split(":").first) || 99, group.name ] }
    end

    def group_key_for(rt)
      return [ "income", "Entradas" ] if rt.typed_income?
      return [ "debts", "Dívidas" ] if rt.typed_installment?

      root = rt.category&.parent || rt.category
      root ? [ "bills:#{root.id}", root.name ] : [ "bills", "Contas" ]
    end

    def occurrences_in(rt, first)
      return 0 if rt.cancelled_on.present? && rt.cancelled_on < first

      schedule_for(rt).occurrences_between(first, first.end_of_month).size
    end

    # The series has an end and this is the last month it shows up.
    def ending_in?(rt, first)
      return false if rt.ends_never?

      next_first = first.next_month
      schedule_for(rt).occurrences_between(next_first, next_first.end_of_month).empty?
    end

    def schedule_for(rt)
      @schedules ||= {}
      @schedules[rt.id] ||= RecurringTransaction::Schedule.for(rt)
    end

    def series
      @series ||= family.recurring_transactions
                        .where(status: "active", bill_type: SERIES_TYPES)
                        .includes(:recurrence_rules, :merchant, category: :parent)
                        .to_a
    end

    def envelopes
      @envelopes ||= family.folego_spending_envelopes.to_a
    end

    def planned_entries
      @planned_entries ||= family.folego_planned_entries
                                 .where(month: from..(from >> (count - 1)))
                                 .to_a
    end
end
