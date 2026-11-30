require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Assistant::Function::GetCashForecastTest < ActiveSupport::TestCase
  include FolegoTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @family.recurring_transactions.destroy_all
  end

  test "returns the plan with the gap and the month results" do
    month = Date.current.beginning_of_month
    folego_series(family: @family, user: @user, name: "Salário", amount: 1_000, first_due_on: month + 4, kind: :income)
    folego_series(family: @family, user: @user, name: "Acordo", amount: 1_478, first_due_on: month + 9, kind: :installment, installments: 3)

    result = Assistant::Function::GetCashForecast.new(@user).call("months" => 4)

    assert_equal 478.0, result[:gap_current_month]
    assert_equal 4, result[:months].size
    assert_equal(-478.0, result[:months].first[:net])
    assert_equal (month >> 3).strftime("%Y-%m"), result[:first_positive_month][0, 7]
  end

  test "explains how to start when there is no plan" do
    result = Assistant::Function::GetCashForecast.new(@user).call

    assert_equal "No plan yet", result[:error]
  end

  test "is offered only with preview features" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => true))
    assert_includes Assistant.function_classes(@user), Assistant::Function::GetCashForecast

    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))
    assert_not_includes Assistant.function_classes(@user), Assistant::Function::GetCashForecast
  end
end
