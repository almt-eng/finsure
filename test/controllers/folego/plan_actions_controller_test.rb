require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Folego::PlanActionsControllerTest < ActionDispatch::IntegrationTest
  include FolegoTestHelper
  include ActiveJob::TestHelper

  setup do
    @user = users(:family_admin)
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => true))
    @family = @user.family
    @family.recurring_transactions.destroy_all
    sign_in @user
    month = Date.current.beginning_of_month
    folego_series(family: @family, user: @user, name: "Salário Fôlego", amount: 1_000, first_due_on: month + 4, kind: :income)
    @loan = folego_series(family: @family, user: @user, name: "Acordo Fôlego", amount: 900, first_due_on: month + 9, kind: :installment, installments: 4)
    @envelope = @family.folego_spending_envelopes.create!(name: "Mercado", monthly_amount: 600, starts_on: month)
  end

  test "every planner page renders with the tabs" do
    [ folego_forecast_path, folego_tracking_path, folego_spending_path, folego_plan_method_path, folego_journey_path, folego_debts_path ].each do |path|
      get path
      assert_response :success, path
      assert_select "nav[aria-label=Planejador] a", 6
    end
  end

  test "asking for adjustments enqueues the AI job and shows it working" do
    assert_enqueued_with(job: Folego::ProposeAdjustmentsJob) do
      post generate_folego_adjustments_path
    end
    assert Folego::Plan.for(@family).adjustments_processing?

    get folego_forecast_path
    assert_select "[data-controller=folego-poll]"
  end

  test "the job saves proposals and returns the plan to idle" do
    Provider::Registry.stubs(:preferred_llm_provider).returns(nil)
    Folego::Plan.for(@family).update!(adjustments_status: "processing")

    Folego::ProposeAdjustmentsJob.perform_now(@family)

    assert_equal "idle", Folego::Plan.for(@family).adjustments_status
    assert @family.folego_adjustments.proposed.any?
  end

  test "apply, undo and dismiss an adjustment" do
    adjustment = Folego::Adjustment.build_for(family: @family, kind: "reduce_envelope", target: @envelope, source: "ai", title: "Reduzir Mercado", new_amount: 400)
    adjustment.save!

    get folego_forecast_path
    assert_match "Reduzir Mercado", response.body

    post apply_folego_adjustment_path(adjustment)
    assert_redirected_to folego_forecast_path(anchor: "ajustes")
    assert_equal 400, @envelope.reload.monthly_amount

    post undo_folego_adjustment_path(adjustment)
    assert_equal 600, @envelope.reload.monthly_amount

    other = Folego::Adjustment.build_for(family: @family, kind: "reduce_envelope", target: @envelope, source: "ai", title: "Outro", new_amount: 500)
    other.save!
    post dismiss_folego_adjustment_path(other)
    assert other.reload.dismissed?
  end

  test "another family's adjustment is not reachable" do
    other_family = families(:empty)
    envelope = other_family.folego_spending_envelopes.create!(name: "X", monthly_amount: 100, starts_on: Date.current)
    adjustment = Folego::Adjustment.build_for(family: other_family, kind: "reduce_envelope", target: envelope, source: "ai", title: "X", new_amount: 50)
    adjustment.save!

    post apply_folego_adjustment_path(adjustment)
    assert_response :not_found
    assert_equal 100, envelope.reload.monthly_amount
  end

  test "choosing a method goes to the journey with the week's activities" do
    patch folego_plan_method_path, params: { method_key: "weekly_envelopes" }
    assert_redirected_to folego_journey_path
    assert_equal "weekly_envelopes", Folego::Plan.for(@family).method_key

    follow_redirect!
    assert_match "Atividades da semana", response.body
    activity = @family.folego_activities.find_by!(key: "challenge")
    assert_not activity.done?

    patch toggle_folego_activity_path(activity)
    assert activity.reload.done?
    patch toggle_folego_activity_path(activity)
    assert_not activity.reload.done?
  end

  test "an unknown method is refused" do
    patch folego_plan_method_path, params: { method_key: "magic" }
    assert_redirected_to folego_plan_method_path
    assert_nil Folego::Plan.for(@family).method_key
  end

  test "debt details accept Brazilian decimals" do
    patch folego_debt_path(@loan), params: { debt: { monthly_interest_rate: "3,5", outstanding_balance: "2.950,00", lender: "Sicoob" } }

    assert_redirected_to folego_debts_path
    detail = Folego::DebtDetail.find_by!(recurring_transaction: @loan)
    assert_equal 3.5, detail.monthly_interest_rate
    assert_equal 2_950, detail.outstanding_balance
    assert_equal "Sicoob", detail.lender

    get folego_debts_path
    assert_match "Quitar hoje economiza", response.body
  end
end
