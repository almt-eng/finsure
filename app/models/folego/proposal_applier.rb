# Writes a reviewed spreadsheet proposal into the family's plan:
#   income / bill / installment -> manual recurring series (via DeclaredBill),
#   envelope -> Folego::SpendingEnvelope, one_off -> Folego::PlannedEntry.
# Only items the user kept are applied, all in one transaction. Re-applying
# the same spreadsheet updates what exists (matched by normalized name)
# instead of duplicating it. Anything that already ended is skipped.
class Folego::ProposalApplier
  class Error < StandardError; end

  DEFAULT_DUE_DAY = 10

  Result = Data.define(:created, :updated, :skipped)

  def initialize(import:, user:, items:, account_id: nil)
    @import = import
    @family = import.family
    @user = user
    @items = items
    @account_id = account_id.presence
    @current = Date.current.beginning_of_month
    @created = 0
    @updated = 0
    @skipped = 0
  end

  def call
    ActiveRecord::Base.transaction do
      @items.each { |item| apply(item.to_h.stringify_keys) }
      @import.update!(status: "applied", proposal: @import.proposal.merge("applied_items" => @items.map(&:to_h)))
      Folego::Plan.for(@import.family).record_version!("Planilha importada: #{@import.filename}")
    end
    Result.new(created: @created, updated: @updated, skipped: @skipped)
  end

  private
    def apply(item)
      return skip! unless truthy?(item["include"])

      case item["kind"]
      when "income", "bill", "installment" then apply_series(item)
      when "envelope" then apply_envelope(item)
      when "one_off" then apply_one_offs(item)
      else skip!
      end
    end

    def apply_series(item)
      amount = decimal(item["amount"])
      return skip! unless amount

      first_month = month(item["first_month"]) || @current
      last_month = month(item["last_month"])
      return skip! if last_month && last_month < @current

      installments = item["installments_total"].to_i if item["installments_total"].present?
      installments = nil unless installments&.positive?
      # Series start this month at the earliest: a start in the past would
      # make the bills pages list every past month as overdue. An installment
      # already under way keeps only the payments still to come.
      if first_month < @current
        installments -= months_between(first_month, @current) if installments
        return skip! if installments && installments <= 0
        first_month = @current
      end

      existing = find_series(item["name"])
      series = existing || RecurringTransaction::DeclaredBill.new(family: @family, user: @user, attrs: {
        name: item["name"],
        amount: amount.to_s("F"),
        is_income: item["kind"] == "income",
        first_due_on: first_month.change(day: DEFAULT_DUE_DAY).iso8601,
        frequency_preset: "monthly",
        category_id: (category_for(item)&.id unless item["kind"] == "income"),
        account_id: @account_id
      }).build
      raise Error, series.errors.full_messages.to_sentence if series.errors.any?

      series.amount = item["kind"] == "income" ? -amount : amount if existing

      if item["kind"] == "installment"
        series.bill_type = "installment"
        if installments && !existing
          series.end_mode = "after_count"
          series.end_after_count = installments
        elsif installments
          # An existing series keeps its own anchor, so its end is set as a
          # date instead of a count that would be measured from that anchor.
          series.end_mode = "on_date"
          series.end_after_count = nil
          series.end_on = (first_month >> (installments - 1)).change(day: DEFAULT_DUE_DAY)
        elsif last_month
          series.end_mode = "on_date"
          series.end_on = last_month.change(day: DEFAULT_DUE_DAY)
        end
      elsif last_month
        series.end_mode = "on_date"
        series.end_on = last_month.change(day: DEFAULT_DUE_DAY)
      end

      saved = existing ? series.save : RecurringTransaction::DeclaredBill.save(series)
      raise Error, "#{item['name']}: #{series.errors.full_messages.to_sentence}" unless saved

      existing ? @updated += 1 : @created += 1
      apply_debt_detail(series, item) if item["kind"] == "installment"
    end

    def months_between(from, to)
      (to.year * 12 + to.month) - (from.year * 12 + from.month)
    end

    def apply_debt_detail(series, item)
      rate = item["monthly_interest_rate"].presence&.to_d
      return unless rate&.positive?

      detail = Folego::DebtDetail.find_or_initialize_by(recurring_transaction: series)
      detail.update!(monthly_interest_rate: rate)
    end

    def apply_envelope(item)
      amount = decimal(item["amount"])
      return skip! unless amount

      last_month = month(item["last_month"])
      return skip! if last_month && last_month < @current

      envelope = @family.folego_spending_envelopes.find { |e| normalize(e.name) == normalize(item["name"]) }
      attrs = {
        name: item["name"],
        monthly_amount: amount,
        category: category_for(item, prefer_group: false),
        starts_on: [ month(item["first_month"]) || @current, @current ].max,
        ends_on: last_month&.end_of_month
      }
      if envelope
        envelope.update!(attrs)
        @updated += 1
      else
        @family.folego_spending_envelopes.create!(attrs)
        @created += 1
      end
    end

    def apply_one_offs(item)
      entries = Array(item["months"]).select { |entry| (m = month(entry["month"])) && m >= @current }
      return skip! if entries.empty?

      entries.each do |entry|
        amount = decimal(entry["amount"])
        next unless amount

        month_date = month(entry["month"])
        existing = @family.folego_planned_entries.in_month(month_date).find { |e| normalize(e.name) == normalize(item["name"]) }
        attrs = { name: item["name"], amount: amount, month: month_date, kind: truthy?(item["is_income"]) ? "income" : "expense", source: "import" }
        if existing
          existing.update!(attrs)
          @updated += 1
        else
          @family.folego_planned_entries.create!(attrs)
          @created += 1
        end
      end
    end

    def find_series(name)
      @series_by_name ||= @family.recurring_transactions.where(status: "active", manual: true).index_by { |rt| normalize(rt.name) }
      @series_by_name[normalize(name)]
    end

    # Bills are grouped by the spreadsheet's own sections ("Casa & Pessoal",
    # "Empresa") so the forecast reads like the sheet the user knows.
    def category_for(item, prefer_group: true)
      name = (prefer_group ? item["group"].presence : nil) || item["category_name"].presence
      return nil if name.blank?

      @categories ||= {}
      @categories[normalize(name)] ||= @family.categories.find { |c| normalize(c.name) == normalize(name) } ||
        @family.categories.create!(name: name.first(60), color: Category::COLORS.sample, lucide_icon: "shapes")
    end

    def normalize(text)
      I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9]+/, " ").strip
    end

    def month(value)
      Date.strptime(value.to_s, "%Y-%m")
    rescue ArgumentError, TypeError
      nil
    end

    def decimal(value)
      number = BigDecimal(value.to_s.tr(",", "."))
      number.positive? && number.finite? ? number.round(2) : nil
    rescue ArgumentError
      nil
    end

    def truthy?(value)
      ActiveModel::Type::Boolean.new.cast(value) == true
    end

    def skip!
      @skipped += 1
      nil
    end
end
