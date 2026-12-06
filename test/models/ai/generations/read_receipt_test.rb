require "test_helper"

# A receipt photo: sent as an image only to a model that can see, with the family's categories
# and today's date, and an answer outside the category list comes back as no category.
class Ai::Generations::ReadReceiptTest < ActiveSupport::TestCase
  ai_capsule!
  setup do
    use_ai_routes(extract_pdf: %w[gpu/qwen3-8b openai/gpt-4.1-mini])
    @family = families(:dylan_family)
    @attachment = Ai::Attachment.new(filename: "receipt.jpg", content_type: "image/jpeg", data: "JPEG")
  end

  def generation = Ai::Generations::ReadReceipt.new(attachment: @attachment, categories: %w[Groceries Transport], today: Date.new(2026, 12, 6),
                                                    family: @family, user: users(:family_admin))

  test "sends the photo to a vision model with the categories and today's date" do
    requests = stub_ai(:extract_pdf, returns: { merchant: "Pão de Açúcar", total: 52.9, date: "2026-12-05", currency: "BRL", category_name: "Groceries" })

    result = generation.call

    assert result.success?
    assert_equal({ merchant: "Pão de Açúcar", total: 52.9, date: "2026-12-05", currency: "BRL", category_name: "Groceries" }, result.value)
    request = requests.sole
    assert_equal "gpt-4.1-mini", request.model.name, "the text-only model is skipped"
    assert_equal [ @attachment ], request.attachments
    assert_match "Today is 2026-12-06", request.instructions
    assert_match "AVAILABLE CATEGORIES: Groceries, Transport", request.input
  end

  test "a category outside the family's list comes back as none" do
    assert_nil generation.coerce({ "merchant" => "X", "total" => 1, "date" => nil, "currency" => "BRL", "category_name" => "Pets" })[:category_name]
  end
end
