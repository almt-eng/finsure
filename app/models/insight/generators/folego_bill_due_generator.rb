# Fôlego: one daily digest of the bills due today and in three days (or on
# the series' own notice day), so the family gets at most one push a day
# about due bills instead of one per bill.
class Insight::Generators::FolegoBillDueGenerator < Insight::Generator
  produces "folego_bill_due"

  NOTICE_DAYS = 3

  def generate
    return [] if family.recurring_transactions_disabled?

    today = family.local_date
    occurrences = RecurringOccurrence.open_bills_due(family, today..(today + 31), series: shared_recurring_transactions)
                                     .select { |o| due_now?(o, today) }
                                     .sort_by { |o| [ o.due_on, -o.resolved_expected_amount.to_d ] }
    return [] if occurrences.empty?

    parts = occurrences.group_by(&:due_on).map do |date, list|
      when_text = date == today ? "hoje" : "em #{(date - today).to_i} dias (#{I18n.l(date, format: '%d/%m')})"
      "#{when_text}: " + list.map { |o| "#{o.recurring_transaction.display_name} #{format_money(o.resolved_expected_amount)}" }.join(", ")
    end
    first = occurrences.first
    title = if occurrences.size == 1
      "#{first.recurring_transaction.display_name} vence #{first.due_on == today ? 'hoje' : "em #{(first.due_on - today).to_i} dias"}"
    else
      "#{occurrences.size} contas vencendo"
    end

    [
      build_insight(
        insight_type: "folego_bill_due",
        priority: "high",
        title: title,
        template_key: "folego_bill_due",
        facts: { summary: "Vencimentos — #{parts.join('; ')}." },
        metadata: { date: today.iso8601, occurrence_ids: occurrences.map(&:id).sort },
        dedup_key: "folego_bill_due:#{today.iso8601}"
      )
    ]
  end

  private
    def due_now?(occurrence, today)
      days = (occurrence.due_on - today).to_i
      notice = occurrence.recurring_transaction.notify_days_before || NOTICE_DAYS
      days.zero? || days == notice
    end
end
