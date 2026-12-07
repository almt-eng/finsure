require "test_helper"

class Folego::SpreadsheetImportTest < ActiveSupport::TestCase
  setup do
    @family = families(:empty)
  end

  test "accepts an xlsx or csv file" do
    import = @family.folego_spreadsheet_imports.new
    import.file.attach(io: StringIO.new("a;b\n1;2\n"), filename: "plano.csv", content_type: "text/csv")

    assert import.valid?
  end

  test "rejects other file types and missing files" do
    import = @family.folego_spreadsheet_imports.new
    assert_not import.valid?

    import.file.attach(io: StringIO.new("x"), filename: "plano.pdf", content_type: "application/pdf")
    assert_not import.valid?
  end

  test "questions are the items the AI could not settle" do
    import = @family.folego_spreadsheet_imports.new(proposal: { "items" => [ { "name" => "A" }, { "name" => "B", "question" => "O que é?" } ] })

    assert_equal [ "B" ], import.questions.map { |i| i["name"] }
  end

  test "envelopes cannot end before they start" do
    envelope = @family.folego_spending_envelopes.new(name: "Mercado", monthly_amount: 10, starts_on: Date.new(2026, 5, 1), ends_on: Date.new(2026, 4, 1))

    assert_not envelope.valid?
  end

  test "the latest import still being read or reviewed, from the last week" do
    old = create_import(status: "review", created_at: 8.days.ago)
    review = create_import(status: "review", created_at: 2.days.ago)
    create_import(status: "failed")
    create_import(status: "applied")

    assert_equal review, @family.folego_spreadsheet_imports.latest_resumable
    assert_not_includes @family.folego_spreadsheet_imports.resumable, old

    reading = create_import(status: "processing")
    assert_equal reading, @family.folego_spreadsheet_imports.latest_resumable
  end

  private
    def create_import(**attributes)
      import = @family.folego_spreadsheet_imports.new(filename: "plano.csv", **attributes)
      import.file.attach(io: StringIO.new("a;b\n"), filename: "plano.csv", content_type: "text/csv")
      import.tap(&:save!)
    end
end
