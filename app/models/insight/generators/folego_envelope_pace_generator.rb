# Fôlego: when real spending says the month will close worse than planned
# and in the red, points to the envelopes running ahead of pace.
class Insight::Generators::FolegoEnvelopePaceGenerator < Insight::Generator
  produces "folego_envelope_pace"

  def generate
    today = family.local_date
    tracker = Folego::MonthTracker.new(family, today: today)
    return [] unless tracker.needs_readjustment?

    ahead = tracker.tracked_envelopes.select { |e| %i[over warning].include?(e.state) }.map { |e| e.envelope.name }
    label = I18n.l(today, format: "%B").capitalize
    summary = "No ritmo atual, #{label.downcase} fecha em #{format_money(tracker.projected_net)}" +
              (ahead.any? ? ", puxado por #{ahead.to_sentence}." : ".") + " Peça um reajuste para o resto do mês."

    [
      build_insight(
        insight_type: "folego_envelope_pace",
        priority: "medium",
        title: "#{label} está gastando acima do ritmo",
        template_key: "folego_envelope_pace",
        facts: { summary: summary },
        metadata: { month: month_token(today), shortfall_bucket: Folego::InsightBuckets.bucket(tracker.shortfall) },
        dedup_key: "folego_envelope_pace:#{month_token(today)}:w#{today.cweek}"
      )
    ]
  end
end
