require "test_helper"

# A planning spreadsheet goes in as text, so any routed model can read it: no vision is needed.
class Ai::Generations::ReadPlanningSheetTest < ActiveSupport::TestCase
  ai_capsule!
  setup do
    use_ai_routes(extract_pdf: %w[gpu/qwen3-8b openai/gpt-4.1-mini])
    @family = families(:dylan_family)
  end

  test "sends the grid as text with the family's categories and the current month" do
    items = [ { row: 1, name: "Aluguel", kind: "bill", group: nil, category_name: "Moradia", amount: 2000.0, first_month: nil, last_month: nil,
                installments_total: nil, monthly_interest_rate: nil, months: [], is_income: false, question: nil, confidence: 0.9 } ]
    requests = stub_ai(:extract_pdf, returns: { items: })

    result = Ai::Generations::ReadPlanningSheet.new(grid: "0\tDescrição\t11\n1\tAluguel\t2000", categories: %w[Moradia Lazer],
                                                     current_month: Date.new(2026, 12, 1), family: @family, user: users(:family_admin)).call

    assert result.success?
    assert_equal "Aluguel", result.value[:items].sole[:name]
    request = requests.sole
    assert_equal "qwen3-8b", request.model.name, "a text grid needs no vision model"
    assert_empty request.attachments
    assert_match "The current month is 2026-12", request.instructions
    assert_match "Moradia, Lazer", request.instructions
    assert_match "1\tAluguel\t2000", request.input
  end
end
