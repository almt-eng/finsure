require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Insight::Generators::FolegoGeneratorsTest < ActiveSupport::TestCase
  include FolegoTestHelper
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @family.recurring_transactions.destroy_all
    @today = @family.local_date
    @month = @today.beginning_of_month
  end

  test "the deficit insight says what is missing and is high priority" do
    folego_series(family: @family, user: @user, name: "Salário", amount: 1_000, first_due_on: @month + 4, kind: :income)
    folego_series(family: @family, user: @user, name: "Acordo", amount: 1_478, first_due_on: @month + 9, kind: :installment, installments: 3)

    insight = Insight::Generators::FolegoMonthlyDeficitGenerator.new(@family).generate.sole

    assert_equal "high", insight.priority
    assert_match Folego::Money.format(478, @family.currency), insight.title
    assert_match "vira positivo em", insight.facts[:summary]
    assert_match "w#{@today.cweek}", insight.dedup_key
  end

  test "the deficit insight stays quiet when both months close in the black" do
    folego_series(family: @family, user: @user, name: "Salário", amount: 5_000, first_due_on: @month + 4, kind: :income)

    assert_empty Insight::Generators::FolegoMonthlyDeficitGenerator.new(@family).generate
  end

  test "the gap bucket only changes when the gap moves by about ten percent" do
    assert_equal Folego::InsightBuckets.bucket(478), Folego::InsightBuckets.bucket(490)
    assert_not_equal Folego::InsightBuckets.bucket(478), Folego::InsightBuckets.bucket(560)
  end

  test "bills due today and in three days come as one digest" do
    # Day 20: the series are due on the 10th, so their own occurrences stay out of the window.
    today = @month + 19
    travel_to(today) do
      rent = folego_series(family: @family, user: @user, name: "Aluguel", amount: 2_000, first_due_on: @month + 9)
      water = folego_series(family: @family, user: @user, name: "Água", amount: 90, first_due_on: @month + 9)
      light = folego_series(family: @family, user: @user, name: "Luz", amount: 200, first_due_on: @month + 9)
      occurrence_for(rent, today)
      occurrence_for(water, today + 3)
      occurrence_for(light, today + 5)

      insight = Insight::Generators::FolegoBillDueGenerator.new(@family).generate.sole

      assert_equal "2 contas vencendo", insight.title
      assert_match "hoje: Aluguel", insight.facts[:summary]
      assert_match "em 3 dias", insight.facts[:summary]
      assert_no_match "Luz", insight.facts[:summary]
      assert_equal "folego_bill_due:#{today.iso8601}", insight.dedup_key
    end
  end

  test "the pace insight flags envelopes running ahead" do
    travel_to(@month + 14) do
      category = @family.categories.create!(name: "Mercado Fôlego", color: "#085041")
      folego_series(family: @family, user: @user, name: "Salário", amount: 3_000, first_due_on: @month + 4, kind: :income)
      @family.folego_spending_envelopes.create!(name: "Mercado", category: category, monthly_amount: 2_500, starts_on: @month)
      create_transaction(amount: 2_400, category: category, date: @month + 13)

      insight = Insight::Generators::FolegoEnvelopePaceGenerator.new(@family).generate.sole

      assert_equal "medium", insight.priority
      assert_match "puxado por Mercado", insight.facts[:summary]
    end
  end

  test "the generators are registered and their types are valid" do
    %w[folego_monthly_deficit folego_bill_due folego_envelope_pace].each do |type|
      assert_includes Insight::TYPES, type
      assert_equal "%{summary}", I18n.t("insights.templates.#{type}", locale: :en, summary: "%{summary}")
    end
    assert_includes Insight::GeneratorRegistry::GENERATORS, Insight::Generators::FolegoBillDueGenerator
  end

  private
    def occurrence_for(series, date)
      series.recurring_occurrences.where(due_on: date).first ||
        RecurringOccurrence.create!(recurring_transaction: series, family: @family, due_on: date, original_due_on: date,
                                    currency: series.currency, expected_amount: series.amount)
    end
end
