# What a family's planning spreadsheet says: each meaningful row as a plan item (income, bill,
# installment, envelope, one-off) for the planner's import review. It reads a file the user
# uploaded, as PDF import does, so it runs as `extract_pdf`: the same routes, consent and data
# manifest ("the document you upload"). The grid goes in as text, so no vision is needed.
# Folego::SpreadsheetInterpreter validates and normalizes every value it returns.
class Ai::Generations::ReadPlanningSheet < Ai::Generation
  feature :extract_pdf
  prompt "read_planning_sheet"
  schema_name "planning_sheet"

  KINDS = %w[income bill installment envelope one_off ignore].freeze

  ITEM = {
    type: "object",
    properties: {
      row: { type: "integer" },
      name: { type: "string" },
      kind: { type: "string", enum: KINDS },
      group: { type: %w[string null] },
      category_name: { type: %w[string null] },
      amount: { type: %w[number null] },
      first_month: { type: %w[string null] },
      last_month: { type: %w[string null] },
      installments_total: { type: %w[integer null] },
      monthly_interest_rate: { type: %w[number null] },
      months: {
        type: "array",
        items: {
          type: "object",
          properties: { month: { type: "string" }, amount: { type: "number" } },
          required: %w[month amount],
          additionalProperties: false
        }
      },
      is_income: { type: "boolean" },
      question: { type: %w[string null] },
      confidence: { type: "number" }
    },
    required: %w[row name kind group category_name amount first_month last_month installments_total
                 monthly_interest_rate months is_income question confidence],
    additionalProperties: false
  }.freeze

  SCHEMA = {
    type: "object",
    properties: { items: { type: "array", items: ITEM } },
    required: %w[items],
    additionalProperties: false
  }.freeze
  schema SCHEMA

  # grid: the rows to classify as TSV, first column the 0-based row number; header: the sheet's
  # first rows for their month columns, when they aren't among those rows; categories: the
  # family's category names; current_month: the first day of the month the plan starts from.
  def initialize(grid:, categories:, current_month:, family:, user: nil, header: nil)
    super(family:, user:)
    @grid, @header, @categories, @current_month = grid, header, categories, current_month
  end

  def prompt_locals
    { grid: @grid, header: @header, categories: @categories, current_month: @current_month.strftime("%Y-%m") }
  end
end
