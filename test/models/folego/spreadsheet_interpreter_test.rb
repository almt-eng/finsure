require "test_helper"

class Folego::SpreadsheetInterpreterTest < ActiveSupport::TestCase
  ai_capsule!

  setup do
    use_ai_routes(extract_pdf: %w[openai/gpt-4.1-mini])
    @family = families(:empty)
    @user = users(:empty)
    @grid = [
      [ "Categoria", "Descrição", "11", "12" ],
      [ "Empréstimos", "Acordo Sicoob 14x", "1000", "1000" ],
      [ "RESUMO", "TOTAL", "1000", "1000" ]
    ]
  end

  test "sends the grid with its row numbers and the current month, and normalizes the items" do
    requests = stub_ai(:extract_pdf, returns: { items: [
      item(row: 1, name: "Acordo Sicoob 14x", kind: "installment", amount: 1000, first_month: "2026-06", last_month: "2027-07"),
      item(row: 2, name: "TOTAL", kind: "ignore"),
      item(row: 9, name: "", kind: "bill", amount: -5, question: "O que é esta linha?")
    ] })

    proposal = interpreter(current_month: Date.new(2026, 11, 1)).call
    items = proposal["items"]

    request = requests.sole
    assert_match "The current month is 2026-11", request.instructions
    assert_match "1\tEmpréstimos\tAcordo Sicoob 14x\t1000\t1000", request.input

    assert_equal 3, items.size
    sicoob = items.first
    assert_equal "installment", sicoob["kind"]
    assert_equal "1000.0", sicoob["amount"]
    assert_equal 14, sicoob["installments_total"]
    assert sicoob["include"]
    assert_not items.second["include"], "ignored rows start excluded"
    assert_nil items.third["amount"], "negative amounts are dropped"
    assert_equal "Sem nome (linha 9)", items.third["name"]
    assert_equal "O que é esta linha?", items.third["question"]
  end

  test "a long sheet is read in parts, each with the header rows, and reports each part" do
    @grid = [ [ "Descrição", "11", "12" ], [ "", "", "" ] ] + Array.new(30) { |i| [ "Conta #{i}", "10", "10" ] }
    requests = stub_ai(:extract_pdf) do |request|
      rows = request.input.split("Rows to classify").last.scan(/^(\d+)\t/).flatten.map(&:to_i)
      { items: rows.map { |row| item(row:, name: "Conta #{row}", kind: row.zero? ? "ignore" : "bill", amount: 10) } }
    end
    parts = []

    items = interpreter(on_progress: ->(part) { parts << part }).call["items"]

    assert_equal 2, requests.size
    assert_equal [ [ 1, 2, 0, 25 ], [ 2, 2, 26, 31 ] ], parts.map { [ _1.number, _1.total, _1.first_row, _1.last_row ] }, "the blank row is skipped"
    assert_no_match "first rows", requests.first.input
    assert_match "0\tDescrição\t11\t12", requests.second.input.split("Rows to classify").first, "later parts carry the header"
    assert_equal 31, items.size
  end

  test "a failed part says which rows it could not read" do
    @grid = Array.new(30) { |i| [ "Conta #{i}", "10" ] }
    calls = 0
    stub_ai(:extract_pdf) do |request|
      calls += 1
      raise Ai::Error::Timeout, "timeout" if calls > 1

      { items: [ item(row: 0, name: "Conta 0", kind: "bill", amount: 10) ] }
    end

    error = assert_raises(Folego::SpreadsheetInterpreter::Error) { interpreter.call }
    assert_equal "A IA não conseguiu ler as linhas 26 a 30. Tente de novo em instantes.", error.message
  end

  test "fails clearly when the AI finds no items" do
    stub_ai(:extract_pdf, returns: { items: [] })

    error = assert_raises(Folego::SpreadsheetInterpreter::Error) { interpreter.call }
    assert_equal "A IA não encontrou itens na planilha.", error.message
  end

  test "the job stores the proposal and moves the import to review" do
    stub_ai(:extract_pdf, returns: { items: [ item(row: 1, name: "Acordo Sicoob", kind: "installment", amount: 1000, installments_total: 14) ] })
    import = build_import("Descrição;11\nAcordo Sicoob;1000\n")

    Folego::InterpretSpreadsheetJob.perform_now(import)

    import.reload
    assert import.review?
    assert_empty import.progress
    assert_equal "Acordo Sicoob", import.items.first["name"]
    assert_equal [ "Descrição", "11" ], import.grid.first
  end

  test "the job marks the import failed with a readable message when the AI fails" do
    stub_ai(:extract_pdf, raises: Ai::Error::Timeout.new("timeout"))
    import = build_import("Descrição;11\nX;1\n")

    Folego::InterpretSpreadsheetJob.perform_now(import)

    assert import.reload.failed?
    assert_equal "A IA não conseguiu ler as linhas 1 a 2. Tente de novo em instantes.", import.error
  end

  private
    def interpreter(current_month: Date.current.beginning_of_month, on_progress: nil)
      Folego::SpreadsheetInterpreter.new(family: @family, user: @user, grid: @grid, current_month:, on_progress:)
    end

    def build_import(csv)
      import = @family.folego_spreadsheet_imports.new(user: @user, filename: "plano.csv")
      import.file.attach(io: StringIO.new(csv), filename: "plano.csv", content_type: "text/csv")
      import.save!
      import
    end

    def item(**attributes)
      { row: 0, name: "", kind: "ignore", group: nil, category_name: nil, amount: nil, first_month: nil, last_month: nil,
        installments_total: nil, monthly_interest_rate: nil, months: [], is_income: false, question: nil, confidence: 0.9 }.merge(attributes)
    end
end
