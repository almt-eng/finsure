# "Why is the money going there?" — up to three plain-language explanations
# computed from the plan itself (no AI call, so they are instant and exact):
# how much of the income debts take, the variable cost that weighs the most,
# and the heaviest fixed bill.
class Folego::SpendingInsights
  Insight = Data.define(:title, :body)

  def initialize(forecast)
    @forecast = forecast
    @month = forecast.current
  end

  def call
    [ debt_share, biggest_variable, heaviest_bill ].compact.first(3)
  end

  private
    def debt_share
      debts = group("debts")
      return nil unless debts && @month.income.positive?

      pct = (debts.total / @month.income * 100).round
      soonest = ending_soon(debts)
      body = "São #{debts.lines.size} parcelas somando #{money(debts.total)} por mês."
      body += " A primeira a acabar é #{soonest[:name]}, em #{I18n.l(soonest[:month], format: '%b/%y')}, e libera #{money(soonest[:amount])}." if soonest
      Insight.new(title: "#{pct}% do que entra vai para dívidas", body: body)
    end

    def biggest_variable
      variable = group("variable")
      line = variable&.lines&.max_by(&:amount)
      return nil unless line

      share = @month.expenses.positive? ? (line.amount / @month.expenses * 100).round : 0
      Insight.new(
        title: "#{line.name} é o gasto que mais depende de você",
        body: "#{money(line.amount)} por mês, #{share}% de tudo o que sai. É o primeiro lugar onde um ajuste aparece no fim do mês."
      )
    end

    def heaviest_bill
      bills = @month.groups.select { |g| g.key.start_with?("bills") }
      line = bills.flat_map(&:lines).max_by(&:amount)
      return nil unless line

      group = bills.find { |g| g.lines.include?(line) }
      share = group.total.positive? ? (line.amount / group.total * 100).round : 0
      Insight.new(
        title: "#{line.name} pesa #{share}% de #{group.name}",
        body: "#{money(line.amount)} por mês. Contas fixas grandes valem uma revisão de plano ou de preço uma vez por ano."
      )
    end

    def group(key)
      @month.groups.find { |g| g.key == key }
    end

    def ending_soon(debts)
      debts.lines.filter_map do |line|
        month = @forecast.months.find { |m| m.ending_names.include?(line.name) }&.month
        { name: line.name, month: month, amount: line.amount } if month
      end.min_by { |entry| entry[:month] }
    end

    def money(amount)
      Folego::Money.format(amount, @forecast.currency)
    end
end
