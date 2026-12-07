# Turns a messy planning spreadsheet grid into a reviewable proposal of
# items (income, bills, installments, envelopes, one-offs). The LLM reads the
# grid; the app validates and normalizes every number it returns. Nothing is
# written to the family's finances here: the proposal waits for review.
class Folego::SpreadsheetInterpreter
  class Error < StandardError; end

  KINDS = Ai::Generations::ReadPlanningSheet::KINDS
  # Rows per AI request: one answer for a whole long sheet runs past the model's output limit.
  ROWS_PER_PART = 25
  # The first rows, sent with every later part for the month of each column.
  HEADER_ROWS = 3

  Part = Data.define(:number, :total, :first_row, :last_row)

  # on_progress: called with an upcoming Part before each AI request, so a page can show it.
  def initialize(family:, grid:, user: nil, current_month: Date.current.beginning_of_month, on_progress: nil)
    @family = family
    @user = user
    @grid = grid
    @current_month = current_month
    @on_progress = on_progress
  end

  def parts
    @parts ||= filled_rows.each_slice(ROWS_PER_PART).to_a
  end

  def call
    raise Error, "A planilha está vazia." if parts.empty?

    items = parts.each_with_index.flat_map do |rows, index|
      part = Part.new(number: index + 1, total: parts.size, first_row: rows.first.first, last_row: rows.last.first)
      @on_progress&.call(part)
      read(rows, part)
    end
    items = items.uniq { |item| item["row"] }
    raise Error, "A IA não encontrou itens na planilha." if items.empty?

    { "items" => items, "current_month" => @current_month.iso8601 }
  end

  private
    def read(rows, part)
      result = Ai::Generations::ReadPlanningSheet.new(
        grid: tsv(rows),
        header: (tsv(header_rows) if part.number > 1),
        categories: categories,
        current_month: @current_month,
        family: @family,
        user: @user
      ).call
      raise Error, unavailable_message(result) if result.unavailable?
      unless result.success?
        Rails.logger.error("[Folego] spreadsheet AI read failed on part #{part.number}/#{part.total}: #{result.error.class}: #{result.error.message.to_s.truncate(300)}")
        raise Error, "A IA não conseguiu ler as linhas #{part.first_row + 1} a #{part.last_row + 1}. Tente de novo em instantes."
      end

      Array(result.value[:items] || result.value["items"]).filter_map { |raw| normalize(raw.deep_stringify_keys) }
    end

    # [row number, cells] for every row with something in it.
    def filled_rows
      @grid.each_with_index.filter_map { |row, index| [ index, row ] if Array(row).any? { |cell| cell.to_s.strip.present? } }
    end

    def header_rows = filled_rows.first(HEADER_ROWS)

    def categories
      @categories ||= @family.categories.pluck(:name).first(80)
    end

    def tsv(rows)
      rows.map { |index, row| ([ index ] + Array(row).map { |cell| cell.to_s.tr("\t\n", "  ") }).join("\t") }.join("\n")
    end

    def normalize(raw)
      kind = raw["kind"].to_s
      return nil unless KINDS.include?(kind)

      name = raw["name"].to_s.strip.first(120)
      name = "Sem nome (linha #{raw['row']})" if name.blank?

      item = {
        "id" => SecureRandom.hex(6),
        "row" => raw["row"].to_i,
        "kind" => kind,
        "name" => name,
        "group" => raw["group"].to_s.strip.presence,
        "category_name" => raw["category_name"].to_s.strip.first(60).presence,
        "amount" => positive_decimal(raw["amount"]),
        "first_month" => month_or_nil(raw["first_month"]),
        "last_month" => month_or_nil(raw["last_month"]),
        "installments_total" => positive_int(raw["installments_total"]),
        "monthly_interest_rate" => rate(raw["monthly_interest_rate"]),
        "months" => one_off_months(raw["months"]),
        "is_income" => kind == "income" || ActiveModel::Type::Boolean.new.cast(raw["is_income"]) == true,
        "question" => raw["question"].to_s.strip.presence,
        "confidence" => raw["confidence"].to_f.clamp(0, 1)
      }

      if item["kind"] == "installment" && item["installments_total"].nil? && item["first_month"] && item["last_month"]
        item["installments_total"] = months_between(item["first_month"], item["last_month"]) + 1
      end

      item["include"] = kind != "ignore"
      item
    end

    def positive_decimal(value)
      number = BigDecimal(value.to_s)
      number.positive? && number.finite? ? number.round(2).to_s("F") : nil
    rescue ArgumentError
      nil
    end

    def positive_int(value)
      number = value.to_i
      number.between?(1, 600) ? number : nil
    end

    def rate(value)
      number = value.to_f
      number.positive? && number < 100 ? number.round(4) : nil
    end

    def month_or_nil(value)
      Date.strptime(value.to_s, "%Y-%m").strftime("%Y-%m")
    rescue ArgumentError, TypeError
      nil
    end

    def one_off_months(value)
      Array(value).filter_map do |entry|
        month = month_or_nil(entry.is_a?(Hash) ? entry["month"] : nil)
        amount = positive_decimal(entry.is_a?(Hash) ? entry["amount"] : nil)
        { "month" => month, "amount" => amount } if month && amount
      end
    end

    def months_between(a, b)
      start = Date.strptime(a, "%Y-%m")
      finish = Date.strptime(b, "%Y-%m")
      (finish.year * 12 + finish.month) - (start.year * 12 + start.month)
    end

    def unavailable_message(result)
      (@user && result.availability.message_for(@user)).presence || "A IA não está disponível agora para ler a planilha."
    end
end
