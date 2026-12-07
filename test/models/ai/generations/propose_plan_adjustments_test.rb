require "test_helper"

# Planner adjustments: the gap and the candidate lines go in as text under the person's AI switch.
class Ai::Generations::ProposePlanAdjustmentsTest < ActiveSupport::TestCase
  ai_capsule!
  setup do
    use_ai_routes(bill_setup: %w[openai/gpt-4.1-mini])
    @family = families(:dylan_family)
  end

  def generation(user: users(:family_admin))
    Ai::Generations::ProposePlanAdjustments.new(summary: "Falta fechar: 360.0 BRL em 2026-12.",
                                                candidates: "reduce_envelope:1 | reduce_envelope | Mercado | 2300 | 2070 | 230",
                                                family: @family, user:)
  end

  test "sends the gap and the candidates and returns the picks" do
    requests = stub_ai(:bill_setup, returns: { adjustments: [ { candidate_id: "reduce_envelope:1", new_amount: nil, title: "Reduzir Mercado", rationale: "Cabe." } ] })

    result = generation.call

    assert result.success?
    assert_equal "reduce_envelope:1", result.value[:adjustments].sole[:candidate_id]
    request = requests.sole
    assert_match "at most 3 candidates", request.instructions
    assert_match "Falta fechar: 360.0 BRL", request.input
    assert_match "reduce_envelope:1 | reduce_envelope | Mercado", request.input
  end

  test "keeps its own prompt on a route that names the bill-setup one" do
    base = ai_test_config
    model = base.models.find { _1.name == "gpt-4.1-mini" }
    Ai::Config.override = Ai::Config.new(endpoints: base.endpoints, models: base.models, vector_store_backend: base.vector_store_backend,
                                         routes: { bill_setup: [ Ai::Route.new(feature: :bill_setup, model:, prompt: "bill_setup") ] })
    requests = stub_ai(:bill_setup, returns: { adjustments: [] })

    generation.call

    assert_match "close their monthly budget gap", requests.sole.instructions
  end

  test "is unavailable when the person turned AI off" do
    user = users(:family_admin)
    user.update!(ai_enabled: false)

    assert generation(user:).call.unavailable?
  end
end
