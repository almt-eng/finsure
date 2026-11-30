module FolegoHelper
  def folego_money(amount, sign: false)
    Folego::Money.format(amount, Current.family.currency, sign: sign)
  end

  def folego_month_label(date, long: false)
    I18n.l(date, format: long ? "%B de %Y" : "%b/%y").then { |text| long ? text.capitalize : text }
  end

  # Bar height (px) for the monthly result chart, scaled to the largest month.
  def folego_bar_height(amount, max, height: 64)
    return 0 if max.to_d.zero?

    [ (amount.to_d.abs / max.to_d * height).round, amount.to_d.zero? ? 0 : 2 ].max
  end

  def folego_net_class(amount)
    amount.to_d.negative? ? "text-[#B4442A]" : "text-[#1D7A5C]"
  end
end
