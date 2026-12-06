# The /hoje and /mes answers: what was spent today and this month on the accounts the user can
# see, with the budget's remaining amount when the month has one. Transfers and excluded or
# one-off transactions are left out, as the budget leaves them out.
class Telegram::Summary
  include ERB::Util

  TODAY_LIMIT = 10
  TOP_CATEGORIES = 3

  def initialize(link)
    @link = link
  end

  def today
    date = Date.current
    entries = Entry.where(id: transactions(date..date).select("entries.id")).order(created_at: :desc).limit(TODAY_LIMIT).to_a
    return I18n.t("telegram.summary.today_empty") if entries.empty?

    lines = entries.map { |entry| "• #{h(entry.name)} · #{h(money(entry.amount.abs, entry.currency))}#{" ↩︎" if entry.amount.negative?}" }
    [ "<b>#{I18n.t("telegram.summary.today_title")}</b>", *lines, "", "#{I18n.t("telegram.summary.spent")} <b>#{h(totals(date..date))}</b>" ].join("\n")
  end

  def month
    start_date, end_date = Budget.period_for(Date.current, family:)
    range = start_date..[ end_date, Date.current ].min
    lines = [ "<b>#{I18n.t("telegram.summary.month_title", start: start_date.strftime(family.date_format))}</b>",
              "#{I18n.t("telegram.summary.spent")} <b>#{h(totals(range))}</b>" ]

    top = top_categories(range)
    if top.any?
      lines << ""
      lines += top.map { |name, amount| "• #{h(name)} · #{h(money(amount, family.currency))}" }
    end

    budget = Budget.find_existing(family, start_date: Date.current, user:)
    if budget&.initialized?
      lines << ""
      lines << I18n.t("telegram.summary.budget_left", amount: h(budget.available_to_spend_money.format))
    end
    lines.join("\n")
  end

  private
    attr_reader :link

    delegate :user, :family, to: :link

    def transactions(range)
      Transaction.joins(:entry)
                 .merge(Entry.excluding_split_parents)
                 .where(entries: { account_id: family.accounts.accessible_by(user).select(:id), date: range, excluded: false })
                 .where.not(kind: Transaction::BUDGET_EXCLUDED_KINDS)
    end

    def expenses(range) = transactions(range).where("entries.amount > 0")

    def totals(range)
      sums = expenses(range).group("entries.currency").sum("entries.amount")
      return money(0, family.currency) if sums.empty?

      sums.map { |currency, amount| money(amount, currency) }.join(" + ")
    end

    def top_categories(range)
      expenses(range).where(entries: { currency: family.currency }).left_joins(:category)
                     .group("categories.name").order(Arel.sql("SUM(entries.amount) DESC")).limit(TOP_CATEGORIES)
                     .sum("entries.amount")
                     .map { |name, amount| [ name || I18n.t("telegram.expense.no_category"), amount ] }
    end

    def money(amount, currency) = Money.new(amount, currency).format
end
