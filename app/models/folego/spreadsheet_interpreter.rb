# Turns a messy planning spreadsheet grid into a reviewable proposal of
# items (income, bills, installments, envelopes, one-offs). The LLM reads the
# grid; the app validates and normalizes every number it returns. Nothing is
# written to the family's finances here: the proposal waits for review.
class Folego::SpreadsheetInterpreter
  class Error < StandardError; end

  KINDS = %w[income bill installment envelope one_off ignore].freeze
  FUNCTION_NAME = "propose_items".freeze

  INSTRUCTIONS = <<~PROMPT.freeze
    You help a Brazilian family turn their personal-finance planning spreadsheet into a monthly plan.
    The spreadsheet is given as a grid (TSV, first column is the 0-based row number). It is often messy:
    mixed month headers ("Mês 03 (Mar)", "11", "01"), rows without a category, totals, notes outside the table.

    Classify every meaningful row into exactly one item and return all of them by calling the #{FUNCTION_NAME} tool.
    Kinds:
    - income: recurring money coming in (salary, rent received, a person's monthly contribution).
    - bill: a recurring fixed cost with a payee (internet, health plan, school, taxes, accountant, software).
    - installment: a debt paid in installments that ends (loans, agreements, "7x", "14x", "20x a 4%").
    - envelope: a variable spending budget with no single payee (groceries, pharmacy, fuel, credit card spending).
    - one_off: an amount in only one or a few specific months (bonus, trip, early payoff, overdue bills).
    - ignore: totals, balances, summaries, headers, empty or meaningless rows.

    Rules:
    - Work out the calendar month of each column. The current month is %{current_month}; columns run forward in time,
      so a header "01" after "12" is January of the next year.
    - amount: the typical monthly value from the current month onward, as a positive number. For one_off, use months
      instead ([{"month": "YYYY-MM", "amount": n}]) and set is_income true when it is money coming in (a bonus).
    - first_month / last_month: "YYYY-MM" of the first and last column with a value. last_month null when it continues to the end.
    - installments_total: total number of payments when the name says it ("14x", "20x") or when the value clearly
      stops; otherwise null. monthly_interest_rate: percent per month when the name says it ("a 4%" => 4), else null.
    - group: the row's category text as written (e.g. "Casa & Pessoal", "Empresa"), or null.
    - category_name: the best match among the family categories (%{categories}), or a short new Portuguese name.
    - question: one short question in Portuguese ONLY when you cannot tell what a row is (e.g. a value with no name).
      Otherwise null. Notes and loose numbers outside the table: kind ignore with a question if they look important.
    - confidence: 0 to 1.
    Names in Portuguese, as the user wrote them, cleaned up (no "(Fim Mês 06)" noise).
  PROMPT

  def initialize(family:, grid:, current_month: Date.current.beginning_of_month)
    @family = family
    @grid = grid
    @current_month = current_month
  end

  def call
    raise Error, "Nenhum provedor de IA configurado." unless llm

    response = llm.chat_response(
      grid_as_tsv,
      model: model,
      instructions: instructions,
      functions: [ function_definition ],
      family: @family
    )
    raise Error, "A IA não respondeu: #{response.error&.message}" unless response.success?

    request = Array(response.data.function_requests).find { |r| r.function_name == FUNCTION_NAME }
    raise Error, "A IA não devolveu os itens." unless request

    args = JSON.parse(request.function_args.presence || "{}")
    items = Array(args["items"]).filter_map { |raw| normalize(raw) }
    raise Error, "A IA não encontrou itens na planilha." if items.empty?

    { "items" => items, "current_month" => @current_month.iso8601 }
  rescue JSON::ParserError
    raise Error, "A resposta da IA veio malformada."
  end

  private
    def llm
      @llm ||= Provider::Registry.preferred_llm_provider
    end

    def model
      llm.respond_to?(:default_model) ? llm.default_model.to_s : ""
    end

    def instructions
      INSTRUCTIONS
        .gsub("%{current_month}", @current_month.strftime("%Y-%m"))
        .gsub("%{categories}", @family.categories.pluck(:name).first(80).join(", ").presence || "none")
    end

    def grid_as_tsv
      @grid.each_with_index.map { |row, index| ([ index ] + row.map { |cell| cell.to_s.tr("\t\n", "  ") }).join("\t") }.join("\n")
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

    def function_definition
      {
        name: FUNCTION_NAME,
        description: "Return every classified spreadsheet row as a plan item.",
        params_schema: {
          type: "object",
          properties: {
            items: {
              type: "array",
              items: {
                type: "object",
                properties: {
                  row: { type: "integer" },
                  name: { type: "string" },
                  kind: { type: "string", enum: KINDS },
                  group: { type: [ "string", "null" ] },
                  category_name: { type: [ "string", "null" ] },
                  amount: { type: [ "number", "null" ] },
                  first_month: { type: [ "string", "null" ] },
                  last_month: { type: [ "string", "null" ] },
                  installments_total: { type: [ "integer", "null" ] },
                  monthly_interest_rate: { type: [ "number", "null" ] },
                  months: {
                    type: "array",
                    items: { type: "object", properties: { month: { type: "string" }, amount: { type: "number" } } }
                  },
                  is_income: { type: "boolean" },
                  question: { type: [ "string", "null" ] },
                  confidence: { type: "number" }
                },
                required: %w[row name kind]
              }
            }
          },
          required: [ "items" ]
        },
        strict: false
      }
    end
end
