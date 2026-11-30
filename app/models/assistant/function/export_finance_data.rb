# Fôlego (fork-only): one read-only call that returns every transaction of a
# period in a compact table (columns + rows), plus monthly totals by category
# and, optionally, the monthly plan. Built for clients that analyze the data
# with code (Claude's analysis tool, spreadsheets) instead of paging through
# get_transactions 100 rows at a time. Respects the user's account access.
class Assistant::Function::ExportFinanceData < Assistant::Function
  MAX_ROWS = 5_000
  MAX_MONTHS = 24
  COLUMNS = %w[date name amount currency kind classification category parent_category merchant account tags is_transfer excluded].freeze

  class << self
    def name
      "export_finance_data"
    end

    def description
      <<~INSTRUCTIONS
        Export the user's financial data for a period in one call, for analysis with code (charts, custom reports,
        spreadsheets). Read-only. Returns:
        - transactions: { columns, rows } — one row per transaction (date, name, amount as a positive number,
          classification income/expense, category and its parent, merchant, account, tags, transfer and excluded
          flags). Up to #{MAX_ROWS} rows; "truncated" tells when there were more (narrow the dates).
        - monthly_by_category: income and expense totals per month and category, transfers and excluded rows left out.
        - plan (when include_plan is true): the planned month-by-month result from the Fôlego planner.
        Period defaults to the last 6 full months plus the current one; at most #{MAX_MONTHS} months.
        Prefer this over get_transactions when you need many rows or a whole period.
      INSTRUCTIONS
    end
  end

  def strict_mode?
    false
  end

  def params_schema
    build_schema(
      properties: {
        start_date: { type: "string", description: "YYYY-MM-DD (default: first day, 6 months ago)" },
        end_date: { type: "string", description: "YYYY-MM-DD (default: today)" },
        include_plan: { type: "boolean", description: "Also return the planned months (default false)" }
      }
    )
  end

  def call(params = {})
    %w[start_date end_date].each do |key|
      return { error: "Invalid #{key}", hint: "Use YYYY-MM-DD." } if params[key].present? && parse_date(params[key]).nil?
    end
    end_date = parse_date(params["end_date"]) || Date.current
    start_date = parse_date(params["start_date"]) || (end_date << 6).beginning_of_month
    return { error: "start_date is after end_date" } if start_date > end_date
    if start_date < (end_date << MAX_MONTHS)
      return { error: "Period too long", hint: "Ask for at most #{MAX_MONTHS} months per call and combine the results." }
    end

    account_ids = user.accessible_accounts.visible.pluck(:id)
    scope = Transaction::Search.new(
      family,
      filters: { "start_date" => start_date.iso8601, "end_date" => end_date.iso8601 },
      accessible_account_ids: account_ids
    ).transactions_scope

    total = scope.count
    transactions = scope.includes({ entry: :account }, { category: :parent }, :merchant, :tags)
                        .reorder("entries.date ASC, entries.id ASC")
                        .limit(MAX_ROWS).to_a
    rows = transactions.map { |txn| row_for(txn) }

    result = {
      currency: family.currency,
      period: { start_date: start_date.iso8601, end_date: end_date.iso8601 },
      transactions: { columns: COLUMNS, rows: rows },
      total_transactions: total,
      truncated: total > MAX_ROWS,
      monthly_by_category: monthly_by_category(transactions)
    }
    result[:plan] = plan if ActiveModel::Type::Boolean.new.cast(params["include_plan"])
    result
  end

  private
    def family
      user.family
    end

    def row_for(txn)
      entry = txn.entry
      category = txn.category
      [
        entry.date.iso8601, entry.name, entry.amount.abs.to_f, entry.currency, txn.kind,
        entry.amount.negative? ? "income" : "expense",
        category&.name, category&.parent&.name, txn.merchant&.name, entry.account.name,
        txn.tags.map(&:name), txn.transfer?, entry.excluded?
      ]
    end

    # Spending and income only: transfers between the family's own accounts
    # and excluded rows would double count.
    def monthly_by_category(transactions)
      sums = Hash.new { |h, k| h[k] = { "income" => 0.to_d, "expense" => 0.to_d } }
      transactions.each do |txn|
        entry = txn.entry
        next if entry.excluded? || txn.transfer?

        month = entry.date.strftime("%Y-%m")
        category = txn.category&.parent&.name || txn.category&.name || "Sem categoria"
        side = entry.amount.negative? ? "income" : "expense"
        sums[[ month, category ]][side] += entry.amount.abs
      end
      sums.sort.map { |(month, category), totals| { month: month, category: category, income: totals["income"].to_f, expense: totals["expense"].to_f } }
    end

    def plan
      forecast = Folego::Forecast.new(family)
      return nil if forecast.empty?

      forecast.months.map { |m| { month: m.month.strftime("%Y-%m"), income: m.income.to_f, expenses: m.expenses.to_f, net: m.net.to_f } }
    end

    def parse_date(value)
      Date.iso8601(value.to_s) if value.present?
    rescue Date::Error
      nil
    end
end
