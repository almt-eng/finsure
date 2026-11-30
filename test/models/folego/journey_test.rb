require "test_helper"
require Rails.root.join("test/support/folego_test_helper").to_s

class Folego::JourneyTest < ActiveSupport::TestCase
  include FolegoTestHelper

  setup do
    @user = users(:empty)
    @family = @user.family
    @month = Date.current.beginning_of_month
  end

  test "an empty plan starts at Organizar with the import activity" do
    activities = Folego::WeeklyActivities.new(@family, user: @user).ensure!

    assert_equal [ "import_plan" ], activities.map(&:key)
    assert_equal "organizar", journey(activities).stages.find { |s| s.state == :current }.key
  end

  test "activities are created once per week and tick themselves off" do
    folego_series(family: @family, user: @user, name: "Salário", amount: 1_000, first_due_on: @month + 4, kind: :income)
    folego_series(family: @family, user: @user, name: "Empréstimo", amount: 1_200, first_due_on: @month + 9, kind: :installment, installments: 10)
    @family.folego_spending_envelopes.create!(name: "Mercado", monthly_amount: 800, starts_on: @month)

    first = Folego::WeeklyActivities.new(@family, user: @user).ensure!
    assert_includes first.map(&:key), "choose_method"
    assert first.any? { |a| a.key.start_with?("debt_balance:") }

    Folego::Plan.for(@family).choose_method!("weekly_envelopes")
    second = Folego::WeeklyActivities.new(@family, user: @user).ensure!

    assert_empty first.map(&:id) - second.map(&:id), "the week's activities are kept, not recreated"
    assert_equal second.map(&:key).uniq.size, second.size
    assert second.find { |a| a.key == "choose_method" }.done?
    assert_equal "controlar", journey(second).stages.find { |s| s.state == :current }.key
  end

  test "the streak counts consecutive weeks with half of the activities done" do
    week = Folego::Activity.week_start_for
    [ week - 14, week - 7 ].each do |start|
      @family.folego_activities.create!(week_start: start, key: "a", title: "A", done_at: Time.current)
      @family.folego_activities.create!(week_start: start, key: "b", title: "B")
    end
    @family.folego_activities.create!(week_start: week - 28, key: "a", title: "A", done_at: Time.current)

    assert_equal 2, journey([]).streak
  end

  test "goals show the debt payoff and the blue-month progress" do
    folego_series(family: @family, user: @user, name: "Salário", amount: 1_000, first_due_on: @month + 4, kind: :income)
    folego_series(family: @family, user: @user, name: "Acordo", amount: 1_200, first_due_on: (@month << 2) + 9, kind: :installment, installments: 10)
    Folego::Plan.for(@family).record_version!("início")

    goals = journey([]).goals

    assert_equal "Fechar o mês no azul", goals.first.title
    assert_equal 0.0, goals.first.progress
    debt = goals.find { |g| g.title == "Quitar Acordo" }
    assert_match "2 de 10 parcelas pagas", debt.detail
  end

  private
    def journey(activities)
      Folego::Journey.new(@family, activities: activities)
    end
end
