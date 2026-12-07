require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Folego::PlannerControllersTest < ActionDispatch::IntegrationTest
  include FolegoTestHelper

  setup do
    @user = users(:family_admin)
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => true))
    @family = @user.family
    sign_in @user
  end

  test "pages redirect away without preview features" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    get folego_forecast_path
    assert_redirected_to root_path
  end

  test "empty plan shows the import invitation" do
    @family.recurring_transactions.destroy_all

    get folego_forecast_path
    assert_response :success
    assert_select "h2", text: "Comece pela sua planilha"
  end

  test "forecast, spending and plan hub render with a plan" do
    folego_series(family: @family, user: @user, name: "Salário Fôlego", amount: 1_000, first_due_on: Date.current.beginning_of_month + 4, kind: :income)
    folego_series(family: @family, user: @user, name: "Empréstimo Fôlego", amount: 1_478, first_due_on: Date.current.beginning_of_month + 9, kind: :installment, installments: 3)
    @family.folego_spending_envelopes.create!(name: "Mercado", monthly_amount: 500, starts_on: Date.current.beginning_of_month)

    get folego_forecast_path
    assert_response :success
    assert_match "Resultado do mês", response.body

    get folego_spending_path
    assert_response :success
    assert_match "Por que está indo assim", response.body

    get plan_path
    assert_response :success
    assert_match "Mês a mês", response.body
  end

  test "uploading a spreadsheet creates an import and queues the AI" do
    file = Rack::Test::UploadedFile.new(StringIO.new("Descrição;11\nUnimed;1677\n"), "text/csv", original_filename: "plano.csv")

    assert_enqueued_with(job: Folego::InterpretSpreadsheetJob) do
      post folego_spreadsheet_imports_path, params: { folego_spreadsheet_import: { file: file } }
    end

    import = @family.folego_spreadsheet_imports.last
    assert_redirected_to folego_spreadsheet_import_path(import)
    assert_equal "plano.csv", import.filename
    # The web process reads the grid itself: in production the worker runs in
    # another container and cannot open files saved to the web's local disk.
    assert_equal [ [ "Descrição", "11" ], [ "Unimed", "1677" ] ], import.grid
  end

  test "an unreadable spreadsheet is refused with the reader's message" do
    file = Rack::Test::UploadedFile.new(StringIO.new("not a zip"), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", original_filename: "plano.xlsx")

    assert_no_enqueued_jobs(only: Folego::InterpretSpreadsheetJob) do
      post folego_spreadsheet_imports_path, params: { folego_spreadsheet_import: { file: file } }
    end
    assert_response :unprocessable_entity
    assert_match "Não consegui abrir o arquivo .xlsx.", response.body
  end

  test "a wrong file type is refused" do
    file = Rack::Test::UploadedFile.new(StringIO.new("x"), "application/pdf", original_filename: "plano.pdf")

    post folego_spreadsheet_imports_path, params: { folego_spreadsheet_import: { file: file } }
    assert_response :unprocessable_entity
  end

  test "reviewing and applying writes the plan" do
    import = @family.folego_spreadsheet_imports.new(user: @user, filename: "plano.csv", status: "review", proposal: {
      "items" => [
        { "id" => "a1", "kind" => "bill", "name" => "Escola Gabi", "amount" => "800", "include" => true, "question" => nil },
        { "id" => "b2", "kind" => "bill", "name" => "Linha estranha", "amount" => "10", "include" => true, "question" => "O que é?" }
      ]
    })
    import.file.attach(io: StringIO.new("a;b\n"), filename: "plano.csv", content_type: "text/csv")
    import.save!

    get folego_spreadsheet_import_path(import)
    assert_response :success
    assert_match "O que é?", response.body

    post apply_folego_spreadsheet_import_path(import), params: { items: { "a1" => { include: "1", amount: "850" }, "b2" => { include: "0" } } }

    assert_redirected_to folego_forecast_path
    assert_equal 850, @family.recurring_transactions.find_by(name: "Escola Gabi").amount
    assert_nil @family.recurring_transactions.find_by(name: "Linha estranha")
    assert import.reload.applied?
  end

  test "a sheet being read shows the part the AI is on, and warns when it goes quiet" do
    import = @family.folego_spreadsheet_imports.new(user: @user, filename: "plano.csv", grid: Array.new(60) { |i| [ "Linha #{i}", "10" ] })
    import.file.attach(io: StringIO.new("a;b\n"), filename: "plano.csv", content_type: "text/csv")
    import.save!
    import.start_reading!
    import.reading_part!(Folego::SpreadsheetInterpreter::Part.new(number: 2, total: 3, first_row: 25, last_row: 49))

    get folego_spreadsheet_import_path(import)
    assert_response :success
    assert_match "60 linhas com conteúdo", response.body
    assert_match "IA lendo a parte 2 de 3", response.body
    assert_match "Linhas 26 a 50", response.body
    assert_no_match "demorando mais que o normal", response.body

    import.update_columns(updated_at: 5.minutes.ago)
    get folego_spreadsheet_import_path(import)
    assert_match "demorando mais que o normal", response.body
  end

  test "a sheet still being read or waiting for review can be reopened from the plan" do
    import = @family.folego_spreadsheet_imports.new(user: @user, filename: "Finanças.xlsx", grid: [ [ "Unimed", "1677" ] ])
    import.file.attach(io: StringIO.new("a;b\n"), filename: "Finanças.csv", content_type: "text/csv")
    import.save!
    import.start_reading!

    [ plan_path, folego_forecast_path, new_folego_spreadsheet_import_path ].each do |path|
      get path
      assert_response :success
      assert_match "A IA ainda está lendo Finanças.xlsx", response.body
      assert_select "a[href=?]", folego_spreadsheet_import_path(import)
    end

    import.update!(status: "review", proposal: { "items" => [] })
    get plan_path
    assert_match "Finanças.xlsx está pronta para conferir", response.body

    import.update!(status: "applied")
    get plan_path
    assert_no_match "Finanças.xlsx", response.body
  end
end
