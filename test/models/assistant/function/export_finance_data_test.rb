require "test_helper"

class Assistant::Function::ExportFinanceDataTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @admin = users(:family_admin)
    @member = users(:family_member)
    @family = @admin.family
    @shared = accounts(:depository)
    @private = accounts(:connected)
    Entry.where(account: [ @shared, @private ]).delete_all
    @food = @family.categories.create!(name: "Comida Fôlego", color: "#085041")
    @bakery = @family.categories.create!(name: "Padaria Fôlego", color: "#085041", parent: @food)
    @start = Date.new(2026, 9, 1)
    create_transaction(account: @shared, name: "Mercado", amount: 300, date: @start + 3, category: @food)
    create_transaction(account: @shared, name: "Pão", amount: 20, date: @start + 4, category: @bakery)
    create_transaction(account: @shared, name: "Salário", amount: -5_000, date: @start + 5)
    create_transaction(account: @shared, name: "Mercado out", amount: 250, date: @start + 33, category: @food)
    create_transaction(account: @private, name: "Segredo", amount: 999, date: @start + 6, category: @food)
  end

  test "exports the period as a compact table with monthly totals by parent category" do
    result = export(@admin, "start_date" => "2026-09-01", "end_date" => "2026-10-31")

    rows = result[:transactions][:rows].map { |row| result[:transactions][:columns].zip(row).to_h }
    assert_equal 5, rows.size
    assert_equal false, result[:truncated]
    bread = rows.find { |r| r["name"] == "Pão" }
    assert_equal [ 20.0, "expense", "Padaria Fôlego", "Comida Fôlego" ], bread.values_at("amount", "classification", "category", "parent_category")

    september = result[:monthly_by_category].find { |m| m[:month] == "2026-09" && m[:category] == "Comida Fôlego" }
    assert_equal 1_319.0, september[:expense], "subcategories roll up into the parent"
    assert result[:monthly_by_category].any? { |m| m[:category] == "Sem categoria" && m[:income] == 5_000.0 }
  end

  test "a member only gets the accounts shared with them" do
    names = export(@member, "start_date" => "2026-09-01", "end_date" => "2026-10-31")[:transactions][:rows].map(&:second)

    assert_not_includes names, "Segredo"
    assert_includes names, "Mercado"
  end

  test "rows beyond the limit are cut and flagged" do
    stub_const(Assistant::Function::ExportFinanceData, :MAX_ROWS, 2) do
      result = export(@admin, "start_date" => "2026-09-01", "end_date" => "2026-10-31")

      assert_equal 2, result[:transactions][:rows].size
      assert_equal 5, result[:total_transactions]
      assert result[:truncated]
    end
  end

  test "rejects bad or too long periods" do
    assert_equal "Invalid start_date", export(@admin, "start_date" => "ontem")[:error]
    assert_equal "Period too long", export(@admin, "start_date" => "2020-01-01", "end_date" => "2026-10-31")[:error]
  end

  test "is listed for chat and MCP with preview features" do
    @admin.update!(preferences: @admin.preferences.merge("preview_features_enabled" => true))
    assert_includes Assistant.function_classes(@admin), Assistant::Function::ExportFinanceData

    @admin.update!(preferences: @admin.preferences.merge("preview_features_enabled" => false))
    assert_not_includes Assistant.function_classes(@admin), Assistant::Function::ExportFinanceData
  end

  private
    def export(user, params)
      Assistant::Function::ExportFinanceData.new(user).call(params)
    end
end
