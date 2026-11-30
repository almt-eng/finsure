# Every concrete change the app knows how to apply, with its suggested new
# value and monthly impact computed from the plan: trim a variable envelope,
# pause a subscription, renegotiate a big fixed bill, push a one-off to a
# later month. The AI only picks among these and explains them, so the
# numbers on screen are always the app's.
class Folego::AdjustmentCandidates
  Candidate = Data.define(:id, :kind, :target, :name, :current_amount, :suggested_amount, :to_month, :impact) do
    def to_prompt_line
      parts = [ id, kind, name, "atual #{current_amount.to_f.round(2)}" ]
      parts << "sugerido #{suggested_amount.to_f.round(2)}" if suggested_amount
      parts << "para #{to_month.strftime('%Y-%m')}" if to_month
      parts << "impacto #{impact.to_f.round(2)}/mês"
      parts.join(" | ")
    end
  end

  ENVELOPE_CUT = 0.10
  BILL_CUT = 0.10
  MAX_BILLS = 5

  def initialize(family, forecast: Folego::Forecast.new(family))
    @family = family
    @forecast = forecast
    @month = forecast.current.month
  end

  def call
    @call ||= (envelopes + subscriptions + bills + one_offs).select { |c| c.impact.positive? }
  end

  def find(id)
    call.find { |candidate| candidate.id == id }
  end

  private
    attr_reader :family, :forecast, :month

    def envelopes
      family.folego_spending_envelopes.active_in(month).map do |envelope|
        suggested = round_down(envelope.monthly_amount * (1 - ENVELOPE_CUT))
        build("reduce_envelope", envelope, envelope.name, envelope.monthly_amount, suggested: suggested)
      end
    end

    def subscriptions
      active_series.select(&:typed_subscription?).map do |rt|
        build("pause_bill", rt, rt.name, rt.amount.abs)
      end
    end

    def bills
      active_series.select(&:typed_bill?).sort_by { |rt| -rt.amount.abs }.first(MAX_BILLS).map do |rt|
        suggested = round_down(rt.amount.abs * (1 - BILL_CUT))
        build("reduce_bill", rt, rt.name, rt.amount.abs, suggested: suggested)
      end
    end

    # A one-off expense this month or next moves to the first later month
    # that can absorb it and still close in the black (else just a month later).
    def one_offs
      family.folego_planned_entries.where(kind: "expense", month: [ month, month.next_month ]).map do |entry|
        build("defer_one_off", entry, entry.name, entry.amount, to_month: landing_month(entry))
      end
    end

    def landing_month(entry)
      forecast.months.find { |m| m.month > entry.month && m.net >= entry.amount }&.month || entry.month.next_month
    end

    def active_series
      @active_series ||= family.recurring_transactions
        .where(status: "active", bill_type: %w[bill subscription])
        .where("amount > 0")
        .to_a
    end

    def build(kind, target, name, current, suggested: nil, to_month: nil)
      impact = case kind
      when "pause_bill", "defer_one_off" then current
      else current - suggested
      end

      Candidate.new(
        id: "#{kind}:#{target.id}",
        kind: kind,
        target: target,
        name: name.presence || "Sem nome",
        current_amount: current.to_d,
        suggested_amount: suggested&.to_d,
        to_month: to_month,
        impact: impact.to_d.round(2)
      )
    end

    # Round to R$ 10 so suggestions read like a person's numbers.
    def round_down(amount)
      (amount.to_d / 10).floor * 10
    end
end
