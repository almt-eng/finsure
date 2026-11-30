# Fôlego: warns when this month or the next is projected to close in the red,
# with what is missing and when the result turns positive on its own. At most
# once a week per month, or sooner when the gap moves by more than ~10%.
class Insight::Generators::FolegoMonthlyDeficitGenerator < Insight::Generator
  produces "folego_monthly_deficit"

  def generate
    forecast = Folego::Forecast.new(family, from: family.local_date)
    return [] if forecast.empty?

    month = forecast.months.first(2).find { |m| m.net.negative? }
    return [] unless month

    gap = -month.net
    label = I18n.l(month.month, format: "%B").capitalize
    turn = forecast.first_positive_month
    summary = "#{label} projeta #{format_money(gap)} de déficit. " +
              (turn ? "O resultado vira positivo em #{I18n.l(turn, format: '%B de %Y')}." : "Nenhum mês dos próximos 12 fecha no azul sem ajustes.") +
              " Veja os ajustes sugeridos para fechar."

    [
      build_insight(
        insight_type: "folego_monthly_deficit",
        priority: "high",
        title: "Faltam #{format_money(gap)} para fechar #{label.downcase}",
        template_key: "folego_monthly_deficit",
        facts: { summary: summary, gap: format_money(gap) },
        metadata: { month: month.month.iso8601, gap_bucket: Folego::InsightBuckets.bucket(gap) },
        dedup_key: "folego_monthly_deficit:#{month_token(month.month)}:w#{family.local_date.cweek}"
      )
    ]
  end
end
