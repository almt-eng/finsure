require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Folego::MonthTrackerTest < ActiveSupport::TestCase
  include FolegoTestHelper
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @family.recurring_transactions.destroy_all
    @today = Date.current.beginning_of_month + 14
    travel_to @today
    @category = @family.categories.create!(name: "Mercado Fôlego", color: "#085041")
    @child = @family.categories.create!(name: "Padaria Fôlego", color: "#085041", parent: @category)
    folego_series(family: @family, user: @user, name: "Salário", amount: 3_000, first_due_on: @today.beginning_of_month + 4, kind: :income)
    @envelope = @family.folego_spending_envelopes.create!(name: "Mercado", category: @category, monthly_amount: 2_000, starts_on: @today.beginning_of_month)
    @untracked = @family.folego_spending_envelopes.create!(name: "Lazer", monthly_amount: 500, starts_on: @today.beginning_of_month)
  end

  teardown { travel_back }

  test "spending rolls up subcategories and the pace projects the month" do
    create_transaction(amount: 1_200, category: @category, date: @today - 3)
    create_transaction(amount: 300, category: @child, date: @today - 1)
    create_transaction(amount: 999, category: @category, date: @today.beginning_of_month - 2) # last month

    tracker = Folego::MonthTracker.new(@family, today: @today)
    mercado = tracker.envelopes.find { |e| e.envelope == @envelope }

    assert_equal 1_500, mercado.spent
    assert_equal :warning, mercado.state
    assert mercado.projected > 2_000
    assert_not tracker.envelopes.find { |e| e.envelope == @untracked }.tracked?
    assert tracker.has_spending_data?
  end

  test "a month heading into the red asks for a readjustment" do
    create_transaction(amount: 2_400, category: @category, date: @today - 1)

    tracker = Folego::MonthTracker.new(@family, today: @today)

    assert_equal 500, tracker.planned_net
    assert tracker.projected_net.negative?
    assert tracker.needs_readjustment?
    assert_equal(-tracker.projected_net, tracker.shortfall)
  end

  test "no spending means no readjustment and the weekly limit is what is left" do
    tracker = Folego::MonthTracker.new(@family, today: @today)

    assert_not tracker.needs_readjustment?
    assert_equal 2_500, tracker.variable_left
    assert_equal (2_500 / 3.0).round(2), tracker.weekly_limit.to_f.round(2)
  end
end
