require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Assistant::Function::FolegoPlanToolsTest < ActiveSupport::TestCase
  include FolegoTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @family.recurring_transactions.destroy_all
    month = Date.current.beginning_of_month
    folego_series(family: @family, user: @user, name: "Salário", amount: 1_000, first_due_on: month + 4, kind: :income)
    @envelope = @family.folego_spending_envelopes.create!(name: "Mercado", monthly_amount: 1_300, starts_on: month)
    Provider::Registry.stubs(:preferred_llm_provider).returns(nil)
  end

  test "simulate shows the month with a candidate without saving it" do
    tool = manage
    candidate = tool.call("action" => "list")[:candidates].find { |c| c[:kind] == "reduce_envelope" }

    result = tool.call("action" => "simulate", "candidate_id" => candidate[:candidate_id], "new_amount" => 900)

    assert_equal 400.0, result[:monthly_impact]
    assert_equal(-300.0, result[:net_before])
    assert result[:closes_month]
    assert_equal 1_300, @envelope.reload.monthly_amount
    assert_empty @family.folego_adjustments
  end

  test "propose then apply and undo through the tool" do
    proposed = manage.call("action" => "propose")[:proposed]
    assert proposed.any?

    applied = manage.call("action" => "apply", "adjustment_id" => proposed.first[:adjustment_id])
    assert_equal "applied", applied[:adjustment][:status]
    assert_equal 1, applied[:plan_version]
    assert_equal 1_170, @envelope.reload.monthly_amount

    undone = manage.call("action" => "undo", "adjustment_id" => proposed.first[:adjustment_id])
    assert_equal "undone", undone[:adjustment][:status]
    assert_equal 1_300, @envelope.reload.monthly_amount
  end

  test "an adjustment from another family is not found" do
    other = families(:empty)
    envelope = other.folego_spending_envelopes.create!(name: "X", monthly_amount: 100, starts_on: Date.current)
    adjustment = Folego::Adjustment.build_for(family: other, kind: "reduce_envelope", target: envelope, source: "ai", title: "X", new_amount: 50)
    adjustment.save!

    assert_equal "Unknown adjustment_id", manage.call("action" => "apply", "adjustment_id" => adjustment.id)[:error]
    assert_equal 100, envelope.reload.monthly_amount
  end

  test "choose a method and read the journey" do
    result = manage.call("action" => "choose_method", "method_key" => "targeted_cut")
    assert_equal "targeted_cut", result[:chosen_method]

    journey = Assistant::Function::GetPlanJourney.new(@user).call
    assert_equal "targeted_cut", journey[:chosen_method]
    assert_equal 3, journey[:methods].size
    assert journey[:activities].any?
    assert_equal "Fechar o mês no azul", journey[:goals].first[:title]
  end

  test "the tools reach MCP only with preview features and guests cannot change the plan" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => true))
    classes = Assistant.function_classes(@user)
    assert_includes classes, Assistant::Function::GetPlanJourney
    assert_includes classes, Assistant::Function::ManagePlanAdjustments

    assert_equal "Guests cannot change the family plan", Assistant::Function::ManagePlanAdjustments.new(family_guest).call("action" => "apply")[:error]
    assert_nil Assistant::Function::ManagePlanAdjustments.new(family_guest).call("action" => "list")[:error]
  end

  private
    def manage
      Assistant::Function::ManagePlanAdjustments.new(@user)
    end
end
