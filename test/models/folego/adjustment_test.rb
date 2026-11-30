require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Folego::AdjustmentTest < ActiveSupport::TestCase
  include FolegoTestHelper

  setup do
    @user = users(:empty)
    @family = @user.family
    @envelope = @family.folego_spending_envelopes.create!(name: "Alimentação", monthly_amount: 3_000, starts_on: Date.current.beginning_of_month)
  end

  test "the impact is computed by the app from the target" do
    adjustment = Folego::Adjustment.build_for(family: @family, kind: "reduce_envelope", target: @envelope, source: "ai", title: "Reduzir", new_amount: 2_700)

    assert_equal 300, adjustment.monthly_impact
  end

  test "applying changes the envelope, records a plan version and undo restores it" do
    adjustment = Folego::Adjustment.build_for(family: @family, kind: "reduce_envelope", target: @envelope, source: "ai", title: "Reduzir Alimentação", new_amount: 2_700)
    adjustment.save!

    adjustment.apply!
    assert_equal 2_700, @envelope.reload.monthly_amount
    assert adjustment.reload.applied?
    assert_equal 1, Folego::Plan.for(@family).version
    assert_match "Reduzir Alimentação", @family.folego_plan_versions.sole.reason

    adjustment.undo!
    assert_equal 3_000, @envelope.reload.monthly_amount
    assert adjustment.reload.undone?
    assert_equal 2, Folego::Plan.for(@family).reload.version
  end

  test "reducing income keeps the negative sign and pausing a bill takes it out of the forecast" do
    salary = folego_series(family: @family, user: @user, name: "Salário", amount: 5_000, first_due_on: Date.current.beginning_of_month + 4, kind: :income)
    gym = folego_series(family: @family, user: @user, name: "Academia", amount: 120, first_due_on: Date.current.beginning_of_month + 9)

    reduce = Folego::Adjustment.build_for(family: @family, kind: "reduce_bill", target: salary, source: "rules", title: "x", new_amount: 4_000)
    reduce.save!
    reduce.apply!
    assert_equal(-4_000, salary.reload.amount)

    pause = Folego::Adjustment.build_for(family: @family, kind: "pause_bill", target: gym, source: "rules", title: "Pausar Academia")
    pause.save!
    assert_equal 120, pause.monthly_impact
    pause.apply!
    assert gym.reload.paused?
    assert_not Folego::Forecast.new(@family).current.groups.flat_map(&:lines).map(&:name).include?("Academia")

    pause.undo!
    assert gym.reload.active?
  end

  test "deferring a one-off moves it to the later month" do
    trip = @family.folego_planned_entries.create!(name: "Viagem", amount: 2_000, kind: "expense", month: Date.current)
    target = Date.current.next_month.next_month.beginning_of_month
    adjustment = Folego::Adjustment.build_for(family: @family, kind: "defer_one_off", target: trip, source: "rules", title: "Adiar", to_month: target)
    adjustment.save!

    adjustment.apply!
    assert_equal target, trip.reload.month
    adjustment.undo!
    assert_equal Date.current.beginning_of_month, trip.reload.month
  end

  test "a dismissed adjustment can no longer be applied" do
    adjustment = Folego::Adjustment.build_for(family: @family, kind: "reduce_envelope", target: @envelope, source: "ai", title: "x", new_amount: 2_500)
    adjustment.save!
    adjustment.dismiss!

    assert_raises(Folego::Adjustment::NotApplicable) { adjustment.apply! }
    assert_equal 3_000, @envelope.reload.monthly_amount
  end
end
