require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class WeeklyCleanup::Detectors::FolegoPlanStatusTest < ActiveSupport::TestCase
  include FolegoTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @family.recurring_transactions.destroy_all
  end

  test "opens the weekly review with the gap and the pending adjustments" do
    month = @family.local_date.beginning_of_month
    folego_series(family: @family, user: @user, name: "Salário", amount: 1_000, first_due_on: month + 4, kind: :income)
    envelope = @family.folego_spending_envelopes.create!(name: "Mercado", monthly_amount: 1_300, starts_on: month)
    Folego::Adjustment.build_for(family: @family, kind: "reduce_envelope", target: envelope, source: "rules", title: "Reduzir Mercado", new_amount: 1_000).save!

    finding = WeeklyCleanup::Detectors::FolegoPlanStatus.new(@family, user: @user).generate

    assert_match "faltam #{Folego::Money.format(300, @family.currency)}", finding.heading
    assert_match "Reduzir Mercado", finding.samples.first
    assert_equal WeeklyCleanup::Detectors::FolegoPlanStatus, WeeklyCleanup::Detector.registry.first
  end

  test "says nothing without a plan" do
    assert_nil WeeklyCleanup::Detectors::FolegoPlanStatus.new(@family, user: @user).generate
  end
end
