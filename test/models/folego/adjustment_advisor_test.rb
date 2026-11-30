require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Folego::AdjustmentAdvisorTest < ActiveSupport::TestCase
  include FolegoTestHelper

  setup do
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

  test "without an AI provider the rules close the gap with the least painful candidates" do
    Provider::Registry.stubs(:preferred_llm_provider).returns(nil)

    picks = Folego::AdjustmentAdvisor.new(@family).call

    assert_equal %w[reduce_envelope pause_bill reduce_bill], picks.map(&:kind), "behavioral cuts first, the fixed bill only to finish the job"
    assert picks.sum(&:monthly_impact) >= 360
    assert picks.all? { |p| p.persisted? && p.proposed? && p.source == "rules" }
  end

  test "the AI picks candidates, its amounts stay within bounds and impacts are the app's" do
    stub_ai([
      { candidate_id: "reduce_envelope:#{@food.id}", new_amount: 100, title: "Cortar mercado", rationale: "Dá para cozinhar mais em casa." },
      { candidate_id: "pause_bill:#{@streaming.id}", new_amount: nil, title: "Pausar Streaming", rationale: "Só por dois meses." },
      { candidate_id: "nope", title: "Inventado", rationale: "x" }
    ])

    picks = Folego::AdjustmentAdvisor.new(@family).call

    assert_equal 2, picks.size
    food = picks.first
    assert_equal "ai", food.source
    assert_equal "Cortar mercado", food.title
    assert_equal 2_070, food.new_amount, "an amount below half of the envelope falls back to the suggestion"
    assert_equal 230, food.monthly_impact
  end

  test "new proposals expire the pending ones" do
    Provider::Registry.stubs(:preferred_llm_provider).returns(nil)
    old = Folego::AdjustmentAdvisor.new(@family).call

    Folego::AdjustmentAdvisor.new(@family).call

    assert old.all? { |a| a.reload.expired? }
    assert_equal 3, @family.folego_adjustments.proposed.count
  end

  test "a failing AI falls back to the rules and reports the error" do
    llm = mock("llm")
    llm.stubs(:default_model).returns("m")
    llm.stubs(:chat_response).returns(Provider::Response.new(success?: false, data: nil, error: StandardError.new("timeout")))
    Provider::Registry.stubs(:preferred_llm_provider).returns(llm)

    advisor = Folego::AdjustmentAdvisor.new(@family)
    picks = advisor.call

    assert picks.any?
    assert_equal "timeout", advisor.error
  end

  private
    def stub_ai(adjustments)
      llm = mock("llm")
      llm.stubs(:default_model).returns("m")
      request = Provider::LlmConcept::ChatFunctionRequest.new(id: "f", call_id: "c", function_name: "propose_adjustments", function_args: { adjustments: adjustments }.to_json)
      reply = Provider::LlmConcept::ChatResponse.new(id: "1", model: "m", messages: [], function_requests: [ request ])
      llm.stubs(:chat_response).returns(Provider::Response.new(success?: true, data: reply, error: nil))
      Provider::Registry.stubs(:preferred_llm_provider).returns(llm)
    end
end
