require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Folego::MethodsTest < ActiveSupport::TestCase
  include FolegoTestHelper

  setup do
    @user = users(:empty)
    @family = @user.family
    @month = Date.current.beginning_of_month
    folego_series(family: @family, user: @user, name: "Salário", amount: 5_000, first_due_on: @month + 4, kind: :income)
    @loan = folego_series(family: @family, user: @user, name: "Empréstimo", amount: 1_000, first_due_on: @month + 9, kind: :installment, installments: 6)
    @food = @family.folego_spending_envelopes.create!(name: "Alimentação", monthly_amount: 3_000, starts_on: @month)
    @fuel = @family.folego_spending_envelopes.create!(name: "Combustível", monthly_amount: 1_400, starts_on: @month)
    # 5.000 in, 5.400 out: 400 missing.
  end

  test "weekly envelopes give the weekly limit that closes the month" do
    option = methods.find("weekly_envelopes")

    assert option.closes
    assert_match Folego::Money.format((4_400 - 400) / 4.33, "USD"), option.result
  end

  test "the targeted cut concentrates on the biggest envelope and becomes adjustments" do
    option = methods.find("targeted_cut")

    assert option.closes
    assert_equal [ @food ], option.adjustments.map(&:target)
    assert_equal 2_600, option.adjustments.first.new_amount
    assert_equal "targeted_cut", methods.recommended_key
  end

  test "attacking the debt uses a bonus that covers it" do
    Folego::DebtDetail.create!(recurring_transaction: @loan, monthly_interest_rate: 4)
    @family.folego_planned_entries.create!(name: "Bônus", amount: 8_000, kind: "income", month: @month.next_month)

    option = methods.find("debt_attack")

    assert option.available
    assert_match "4% ao mês", option.tagline
    assert_match "Quitando Empréstimo com Bônus", option.result
  end

  test "choosing the targeted cut saves its adjustments and a plan version" do
    Folego::Plan.for(@family).choose_method!("targeted_cut")

    plan = Folego::Plan.for(@family)
    assert_equal "targeted_cut", plan.method_key
    assert_equal 1, plan.version
    assert_equal [ "method" ], @family.folego_adjustments.proposed.pluck(:source).uniq
  end

  test "an unavailable method cannot be chosen" do
    @family.folego_spending_envelopes.destroy_all
    @family.recurring_transactions.where(bill_type: "installment").destroy_all

    assert_raises(ArgumentError) { Folego::Plan.for(@family).choose_method!("weekly_envelopes") }
  end

  private
    def methods
      Folego::Methods.new(@family)
    end
end
