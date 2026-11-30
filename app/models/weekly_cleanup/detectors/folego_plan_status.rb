# Fôlego (fork-only): opens the weekly review with where the monthly plan
# stands: what is missing to close the month and the adjustments waiting
# for a decision.
class WeeklyCleanup::Detectors::FolegoPlanStatus < WeeklyCleanup::Detector
  def generate
    forecast = Folego::Forecast.new(family, from: today)
    return nil if forecast.empty?

    pending = family.folego_adjustments.proposed.order(monthly_impact: :desc).to_a
    money = ->(amount) { Folego::Money.format(amount, family.currency) }
    month = I18n.l(forecast.current.month, format: "%B")
    heading = forecast.gap.positive? ? "Plano do mês: faltam #{money.(forecast.gap)} para fechar #{month}" : "Plano do mês: #{month} fecha no azul (#{money.(forecast.current.net)})"
    samples = pending.map { |a| "Ajuste pendente: #{a.title} (#{money.(a.monthly_impact)}/mês)" }
    samples << "Vira positivo em #{I18n.l(forecast.first_positive_month, format: '%B de %Y')}." if forecast.gap.positive? && forecast.first_positive_month

    Finding.new(key: self.class.key, heading: heading, count: [ pending.size, 1 ].max, samples: samples.first(MAX_SAMPLES))
  end
end
