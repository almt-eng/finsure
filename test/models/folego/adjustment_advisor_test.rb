require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Folego::AdjustmentAdvisorTest < ActiveSupport::TestCase
  include FolegoTestHelper
  ai_capsule!

  setup do
    use_ai_routes(bill_setup: %w[openai/gpt-4.1-mini])
    @user = users(:empty)
    @family = @user.family
    month = Date.current.beginning_of_month
    folego_series(family: @family, user: @user, name: "Salário", amount: 4_000, first_due_on: month + 4, kind: :income)
    folego_series(family: @family, user: @user, name: "Aluguel", amount: 2_000, first_due_on: month + 9)
    @streaming = folego_series(family: @family, user: @user, name: "Streaming", amount: 60, first_due_on: month + 9)
    @streaming.update!(bill_type: "subscription")
    @food = @family.folego_spending_envelopes.create!(name: "Alimentação", monthly_amount: 2_300, starts_on: month)
    # 4.000 in, 4.360 out: 360 missing.
  end

  test "without AI the rules close the gap with the least painful candidates" do
    use_no_ai

    picks = Folego::AdjustmentAdvisor.new(@family, user: @user).call

    assert_equal %w[reduce_envelope pause_bill reduce_bill], picks.map(&:kind), "behavioral cuts first, the fixed bill only to finish the job"
    assert picks.sum(&:monthly_impact) >= 360
    assert picks.all? { |p| p.persisted? && p.proposed? && p.source == "rules" }
  end

  test "the AI picks candidates, its amounts stay within bounds and impacts are the app's" do
    requests = stub_ai(:bill_setup, returns: { adjustments: [
      { candidate_id: "reduce_envelope:#{@food.id}", new_amount: 100, title: "Cortar mercado", rationale: "Dá para cozinhar mais em casa." },
      { candidate_id: "pause_bill:#{@streaming.id}", new_amount: nil, title: "Pausar Streaming", rationale: "Só por dois meses." },
      { candidate_id: "nope", new_amount: nil, title: "Inventado", rationale: "x" }
    ] })

    picks = Folego::AdjustmentAdvisor.new(@family, user: @user).call

    request = requests.sole
    assert_match "Falta fechar: 360.0", request.input
    assert_match "reduce_envelope:#{@food.id}", request.input

    assert_equal 2, picks.size
    food = picks.first
    assert_equal "ai", food.source
    assert_equal "Cortar mercado", food.title
    assert_equal 2_070, food.new_amount, "an amount below half of the envelope falls back to the suggestion"
    assert_equal 230, food.monthly_impact
  end

  test "AI is not used without a person whose AI switch is on" do
    stub_ai(:bill_setup) { flunk "no AI call expected" }
    @user.update!(ai_enabled: false)

    assert Folego::AdjustmentAdvisor.new(@family, user: @user).call.all? { |p| p.source == "rules" }
    assert Folego::AdjustmentAdvisor.new(@family).call.all? { |p| p.source == "rules" }
  end

  test "new proposals expire the pending ones" do
    use_no_ai
    old = Folego::AdjustmentAdvisor.new(@family).call

    Folego::AdjustmentAdvisor.new(@family).call

    assert old.all? { |a| a.reload.expired? }
    assert_equal 3, @family.folego_adjustments.proposed.count
  end

  test "a failing AI falls back to the rules and reports the error" do
    stub_ai(:bill_setup, raises: Ai::Error::Timeout.new("timeout"))

    advisor = Folego::AdjustmentAdvisor.new(@family, user: @user)
    picks = advisor.call

    assert picks.any?
    assert picks.all? { |p| p.source == "rules" }
    assert_equal "A IA não conseguiu montar os ajustes agora; usei a regra padrão.", advisor.error
  end
end
