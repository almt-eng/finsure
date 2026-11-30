require "test_helper"

class Folego::ProposalApplierTest < ActiveSupport::TestCase
  setup do
    @user = users(:empty)
    @family = @user.family
    travel_to Date.new(2026, 11, 20)
    @import = @family.folego_spreadsheet_imports.new(filename: "plano.csv", status: "review")
    @import.file.attach(io: StringIO.new("a;b\n"), filename: "plano.csv", content_type: "text/csv")
    @import.save!
  end

  teardown { travel_back }

  test "creates series, envelopes and one-offs from the reviewed items" do
    result = apply(items)

    assert_equal 2, result.skipped, "the ignored row and the bill that already ended"
    salary = @family.recurring_transactions.find_by(name: "Rendimento Mensal")
    assert salary.typed_income?
    assert_equal(-14_300, salary.amount)

    loan = @family.recurring_transactions.find_by(name: "Empréstimo 19k")
    assert loan.typed_installment?
    assert_equal 13, loan.end_after_count, "8 of 20 payments were before November"
    assert_equal Date.new(2026, 11, 10), loan.anchor_date
    assert_equal 4, Folego::DebtDetail.find_by(recurring_transaction: loan).monthly_interest_rate

    unimed = @family.recurring_transactions.find_by(name: "Unimed")
    assert_equal "Casa & Pessoal", unimed.category.name

    envelope = @family.folego_spending_envelopes.find_by(name: "Alimentação")
    assert_equal 3_000, envelope.monthly_amount

    bonus = @family.folego_planned_entries.sole
    assert_equal "income", bonus.kind
    assert_equal Date.new(2027, 7, 1), bonus.month

    assert_nil @family.recurring_transactions.find_by(name: "Faculdade"), "a bill that ended in June is not created"
    assert @import.reload.applied?
  end

  test "the forecast of the applied plan ends the loan in its last month" do
    apply(items)

    by_month = Folego::Forecast.new(@family, from: Date.new(2026, 11, 1), months: 14).months.index_by(&:month)

    assert_includes by_month[Date.new(2027, 11, 1)].ending_names, "Empréstimo 19k"
    assert_equal 0, by_month[Date.new(2027, 12, 1)].groups.count { |g| g.key == "debts" }
  end

  test "applying the same spreadsheet twice does not duplicate anything" do
    apply(items)
    import2 = @family.folego_spreadsheet_imports.new(filename: "plano.csv", status: "review")
    import2.file.attach(io: StringIO.new("a;b\n"), filename: "plano.csv", content_type: "text/csv")
    import2.save!
    changed = items.map { |i| i["name"] == "Unimed" ? i.merge("amount" => "1800") : i }

    Folego::ProposalApplier.new(import: import2, user: @user, items: changed).call

    assert_equal 1, @family.recurring_transactions.where(name: "Unimed").count
    assert_equal 1_800, @family.recurring_transactions.find_by(name: "Unimed").amount
    assert_equal 1, @family.folego_spending_envelopes.count
    assert_equal 1, @family.folego_planned_entries.count
  end

  private
    def apply(list)
      Folego::ProposalApplier.new(import: @import, user: @user, items: list).call
    end

    def items
      [
        { "kind" => "income", "name" => "Rendimento Mensal", "amount" => "14300", "first_month" => "2026-03", "include" => true },
        { "kind" => "bill", "name" => "Unimed", "amount" => "1677", "group" => "Casa & Pessoal", "first_month" => "2026-03", "include" => true },
        { "kind" => "bill", "name" => "Faculdade", "amount" => "816", "first_month" => "2026-03", "last_month" => "2026-06", "include" => true },
        { "kind" => "installment", "name" => "Empréstimo 19k", "amount" => "1471.63", "first_month" => "2026-04", "installments_total" => 20, "monthly_interest_rate" => 4, "include" => true },
        { "kind" => "envelope", "name" => "Alimentação", "amount" => "3000", "category_name" => "Alimentação", "first_month" => "2026-03", "include" => true },
        { "kind" => "one_off", "name" => "Bônus Anual", "is_income" => true, "months" => [ { "month" => "2026-07", "amount" => "14000" }, { "month" => "2027-07", "amount" => "14000" } ], "include" => true },
        { "kind" => "ignore", "name" => "TOTAL", "include" => false }
      ]
    end
end
