# Whole-unit money formatting for the planner screens ("R$ 1.478"), where
# cents only add noise to a monthly plan.
module Folego::Money
  def self.format(amount, currency = "BRL", sign: false)
    value = amount.to_d.round
    text = ::Money.new(value.abs, currency).format(precision: 0)
    return text unless sign

    value.negative? ? "−#{text}" : "+#{text}"
  end
end
