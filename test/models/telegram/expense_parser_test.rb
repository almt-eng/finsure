require "test_helper"

class Telegram::ExpenseParserTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 12, 6)

  def parse(text) = Telegram::ExpenseParser.parse(text, today: TODAY)

  test "reads an amount with a comma and the payee after a preposition" do
    result = parse("gastei 52,90 no mercado")

    assert_equal BigDecimal("52.90"), result.amount
    assert_equal "Mercado", result.name
    assert_equal TODAY, result.date
    assert_equal :expense, result.kind
  end

  test "reads a payee before a bare amount" do
    result = parse("uber 23")

    assert_equal BigDecimal("23"), result.amount
    assert_equal "Uber", result.name
  end

  test "reads thousands separators, R$ and reais" do
    assert_equal BigDecimal("1234.56"), parse("aluguel R$ 1.234,56").amount
    assert_equal BigDecimal("1200"), parse("aluguel 1.200").amount
    assert_equal BigDecimal("18.5"), parse("farmácia 18.50 reais").amount
  end

  test "prefers the number that looks like money" do
    result = parse("99 táxi 23,50")

    assert_equal BigDecimal("23.50"), result.amount
    assert_equal "99 táxi", result.name
  end

  test "reads relative days and dd/mm dates" do
    assert_equal TODAY - 1, parse("ontem padaria 9").date
    assert_equal TODAY - 2, parse("anteontem padaria 9").date
    result = parse("03/12 padaria 9")
    assert_equal Date.new(2026, 12, 3), result.date
    assert_equal BigDecimal("9"), result.amount
    assert_equal Date.new(2025, 12, 20), parse("20/12 presente 50").date, "a day-month in the future is last year's"
  end

  test "reads income" do
    result = parse("recebi 3.200 salário")

    assert_equal :income, result.kind
    assert_equal BigDecimal("3200"), result.amount
  end

  test "questions, commands and long sentences are not expenses" do
    assert_nil parse("quanto ainda posso gastar este mês?")
    assert_nil parse("o que vence esta semana")
    assert_nil parse("quanto gastei com uber em 2025")
    assert_nil parse("/hoje")
    assert_nil parse("mercado")
    assert_nil parse("hoje eu fui no mercado com a minha esposa e gastamos 300 reais lá")
  end

  test "an amount alone gets no name" do
    assert_nil parse("52,90").name
  end
end
