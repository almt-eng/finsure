# An installment series seen as a debt: how many payments are left, when it
# ends, what is left to pay nominally and how much paying it off today saves
# when the payoff balance is known.
class Folego::Debt
  HORIZON_MONTHS = 120

  attr_reader :series, :detail

  def self.for_family(family, from: Date.current)
    series = family.recurring_transactions.where(status: "active", bill_type: "installment").includes(:recurrence_rules).order(amount: :desc).to_a
    details = Folego::DebtDetail.where(recurring_transaction_id: series.map(&:id)).index_by(&:recurring_transaction_id)
    series.map { |rt| new(rt, details[rt.id], from: from) }
  end

  def initialize(series, detail, from: Date.current)
    @series = series
    @detail = detail
    @from = from.beginning_of_month
  end

  delegate :id, :name, to: :series

  def monthly_amount
    series.amount.abs
  end

  def remaining_count
    return nil if series.ends_never?

    upcoming.size
  end

  def last_due_on
    upcoming.last&.to_date unless series.ends_never?
  end

  def nominal_left
    remaining_count && monthly_amount * remaining_count
  end

  def payoff_savings
    return nil unless detail&.outstanding_balance && nominal_left

    nominal_left - detail.outstanding_balance
  end

  private
    def upcoming
      @upcoming ||= RecurringTransaction::Schedule.for(series).occurrences_between(@from, @from >> HORIZON_MONTHS)
    end
end
