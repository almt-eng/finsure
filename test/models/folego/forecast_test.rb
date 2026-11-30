require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Folego::ForecastTest < ActiveSupport::TestCase
  include FolegoTestHelper

  setup do
    @user = users(:empty)
    @family = @user.family
    @from = Date.new(2026, 11, 1)
  end

  test "a monthly bill counts in every month and income offsets it" do
    folego_series(family: @family, user: @user, name: "Salário", amount: 14_300, first_due_on: Date.new(2026, 1, 5), kind: :income)
    folego_series(family: @family, user: @user, name: "Unimed", amount: 1_677, first_due_on: Date.new(2026, 1, 10))

    months = Folego::Forecast.new(@family, from: @from, months: 3).months

    assert_equal 3, months.size
    months.each do |month|
      assert_equal 14_300, month.income
      assert_equal 1_677, month.expenses
      assert_equal 12_623, month.net
    end
    assert_equal 12_623 * 3, months.last.cumulative
  end

  test "an installment stops after its last payment and is flagged as ending" do
    folego_series(family: @family, user: @user, name: "Salário", amount: 900, first_due_on: Date.new(2026, 1, 5), kind: :income)
    # 14 payments from June 2026: the last one is July 2027.
    folego_series(family: @family, user: @user, name: "Acordo Sicoob", amount: 1_000, first_due_on: Date.new(2026, 6, 10),
                  kind: :installment, installments: 14)

    forecast = Folego::Forecast.new(@family, from: @from, months: 12)
    by_month = forecast.months.index_by(&:month)

    assert_equal 1_000, by_month[Date.new(2027, 7, 1)].expenses
    assert_includes by_month[Date.new(2027, 7, 1)].ending_names, "Acordo Sicoob"
    assert_equal 0, by_month[Date.new(2027, 8, 1)].expenses
    assert_equal Date.new(2027, 8, 1), forecast.first_positive_month
    assert_equal "Dívidas", by_month[Date.new(2026, 11, 1)].expense_groups.first.name
  end

  test "envelopes respect their end and planned entries land in their month" do
    @family.folego_spending_envelopes.create!(name: "Alimentação", monthly_amount: 3_000, starts_on: Date.new(2026, 3, 1), ends_on: Date.new(2026, 12, 31))
    @family.folego_planned_entries.create!(name: "Bônus", amount: 14_000, kind: "income", month: Date.new(2027, 1, 15))

    months = Folego::Forecast.new(@family, from: @from, months: 3).months

    assert_equal [ 3_000, 3_000, 0 ], months.map(&:expenses)
    assert_equal [ 0, 0, 14_000 ], months.map(&:income)
    assert_equal "Gastos variáveis", months.first.groups.first.name
  end

  test "the gap is what is missing to close the current month" do
    folego_series(family: @family, user: @user, name: "Salário", amount: 1_000, first_due_on: Date.new(2026, 1, 5), kind: :income)
    folego_series(family: @family, user: @user, name: "Aluguel", amount: 1_478, first_due_on: Date.new(2026, 1, 10))

    forecast = Folego::Forecast.new(@family, from: @from, months: 2)

    assert_equal 478, forecast.gap
    assert_nil forecast.first_positive_month
  end

  test "paused series and transfers stay out" do
    paused = folego_series(family: @family, user: @user, name: "Academia", amount: 100, first_due_on: Date.new(2026, 1, 10))
    paused.update!(status: "paused")

    forecast = Folego::Forecast.new(@family, from: @from, months: 1)

    assert_equal 0, forecast.current.expenses
  end

  test "a family with nothing planned is empty" do
    assert Folego::Forecast.new(@family, from: @from).empty?
  end
end
