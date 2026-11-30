require "test_helper"

class Folego::SpreadsheetInterpreterTest < ActiveSupport::TestCase
  setup do
    @family = families(:empty)
    @grid = [
      [ "Categoria", "Descrição", "11", "12" ],
      [ "Empréstimos", "Acordo Sicoob 14x", "1000", "1000" ],
      [ "RESUMO", "TOTAL", "1000", "1000" ]
    ]
    @llm = mock("llm")
    @llm.stubs(:default_model).returns("claude-test")
    Provider::Registry.stubs(:preferred_llm_provider).returns(@llm)
  end

  test "normalizes the items the AI proposes" do
    stub_items([
      { row: 1, name: "Acordo Sicoob 14x", kind: "installment", amount: 1000, first_month: "2026-06", last_month: "2027-07", monthly_interest_rate: nil },
      { row: 2, name: "TOTAL", kind: "ignore" },
      { row: 9, name: "", kind: "bill", amount: "-5", question: "O que é esta linha?" },
      { row: 10, name: "Coisa", kind: "weird" }
    ])

    proposal = Folego::SpreadsheetInterpreter.new(family: @family, grid: @grid, current_month: Date.new(2026, 11, 1)).call
    items = proposal["items"]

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

  test "fails clearly when the AI does not call the tool" do
    reply = Provider::LlmConcept::ChatResponse.new(id: "1", model: "m", messages: [], function_requests: [])
    @llm.stubs(:chat_response).returns(Provider::Response.new(success?: true, data: reply, error: nil))

    assert_raises(Folego::SpreadsheetInterpreter::Error) do
      Folego::SpreadsheetInterpreter.new(family: @family, grid: @grid).call
    end
  end

  test "the job stores the proposal and moves the import to review" do
    stub_items([ { row: 1, name: "Acordo Sicoob", kind: "installment", amount: 1000, installments_total: 14 } ])
    import = @family.folego_spreadsheet_imports.new(filename: "plano.csv")
    import.file.attach(io: StringIO.new("Descrição;11\nAcordo Sicoob;1000\n"), filename: "plano.csv", content_type: "text/csv")
    import.save!

    Folego::InterpretSpreadsheetJob.perform_now(import)

    import.reload
    assert import.review?
    assert_equal "Acordo Sicoob", import.items.first["name"]
    assert_equal [ "Descrição", "11" ], import.grid.first
  end

  test "the job marks the import failed with a readable message" do
    @llm.stubs(:chat_response).returns(Provider::Response.new(success?: false, data: nil, error: StandardError.new("timeout")))
    import = @family.folego_spreadsheet_imports.new(filename: "plano.csv")
    import.file.attach(io: StringIO.new("Descrição;11\nX;1\n"), filename: "plano.csv", content_type: "text/csv")
    import.save!

    Folego::InterpretSpreadsheetJob.perform_now(import)

    assert import.reload.failed?
    assert_includes import.error, "timeout"
  end

  private
    def stub_items(items)
      request = Provider::LlmConcept::ChatFunctionRequest.new(
        id: "f1", call_id: "c1", function_name: "propose_items", function_args: { items: items }.to_json
      )
      reply = Provider::LlmConcept::ChatResponse.new(id: "1", model: "m", messages: [], function_requests: [ request ])
      @llm.stubs(:chat_response).returns(Provider::Response.new(success?: true, data: reply, error: nil))
    end
end
