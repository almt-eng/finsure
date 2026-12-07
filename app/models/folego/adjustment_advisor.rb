# Proposes up to three adjustments to close a monthly gap. The app builds the
# candidates and computes every impact; the AI picks the combination that
# fits this family and writes a short reason for each. When AI is unavailable
# for the person asking, or fails, a greedy rule picks the biggest impacts
# instead, so the user always gets a proposal.
class Folego::AdjustmentAdvisor
  MAX = 3
  RATIONALES = {
    "reduce_envelope" => "Gasto do dia a dia: é onde um ajuste depende só de você e aparece já neste mês.",
    "pause_bill" => "Assinatura que pode ficar pausada até o mês fechar no azul.",
    "reduce_bill" => "Conta fixa grande: vale pedir desconto, trocar de plano ou renegociar.",
    "defer_one_off" => "Gasto avulso que pode esperar um mês com folga."
  }.freeze

  def initialize(family, user: nil, forecast: Folego::Forecast.new(family), gap: nil, source: "ai", context: nil)
    @family = family
    @user = user
    @forecast = forecast
    @gap = gap || forecast.gap
    @source = source
    @context = context
  end

  # Returns the saved proposals. `error` holds the AI failure, if any.
  attr_reader :error

  def call
    candidates = Folego::AdjustmentCandidates.new(family, forecast: forecast)
    return [] if candidates.call.empty?

    picks = ai_picks(candidates) || rule_picks(candidates)

    Folego::Adjustment.transaction do
      family.folego_adjustments.proposed.update_all(status: "expired", updated_at: Time.current)
      picks.each(&:save!)
    end
    picks
  end

  private
    attr_reader :family, :user, :forecast, :gap, :source, :context

    def rule_picks(candidates)
      chosen = []
      covered = 0
      candidates.call.sort_by { |c| [ priority(c.kind), -c.impact ] }.each do |candidate|
        break if chosen.size >= MAX || (gap.positive? && covered >= gap)

        chosen << candidate
        covered += candidate.impact
      end
      chosen.map { |c| adjustment_for(c, source: source == "ai" ? "rules" : source, rationale: RATIONALES[c.kind]) }
    end

    def priority(kind)
      %w[reduce_envelope pause_bill defer_one_off reduce_bill].index(kind)
    end

    def ai_picks(candidates)
      result = Ai::Generations::ProposePlanAdjustments.new(
        summary: summary, candidates: candidates.call.map(&:to_prompt_line).join("\n"), family: family, user: user
      ).call
      return nil if result.unavailable?

      unless result.success?
        @error = "A IA não conseguiu montar os ajustes agora; usei a regra padrão."
        Rails.logger.warn("[Folego] adjustment AI failed: #{result.error.class}: #{result.error&.message}")
        return nil
      end

      raw = result.value[:adjustments] || result.value["adjustments"]
      Array(raw).filter_map { |pick| from_ai(pick.to_h.stringify_keys, candidates) }.uniq(&:target).first(MAX).presence
    end

    def from_ai(raw, candidates)
      candidate = candidates.find(raw["candidate_id"].to_s)
      return nil unless candidate

      adjustment_for(
        candidate,
        source: source,
        title: raw["title"].to_s.strip.first(80).presence,
        rationale: raw["rationale"].to_s.strip.first(400).presence || RATIONALES[candidate.kind],
        new_amount: bounded_amount(candidate, raw["new_amount"])
      )
    end

    def bounded_amount(candidate, value)
      return candidate.suggested_amount if candidate.suggested_amount.nil? || value.blank?

      amount = value.to_d
      amount.between?(candidate.current_amount * 0.5, candidate.current_amount - 1) ? amount.round(2) : candidate.suggested_amount
    rescue ArgumentError
      candidate.suggested_amount
    end

    def adjustment_for(candidate, source:, rationale:, title: nil, new_amount: candidate.suggested_amount)
      Folego::Adjustment.build_for(
        family: family,
        kind: candidate.kind,
        target: candidate.target,
        source: source,
        title: title || default_title(candidate, new_amount),
        rationale: rationale,
        new_amount: new_amount,
        to_month: candidate.to_month
      )
    end

    def default_title(candidate, new_amount)
      case candidate.kind
      when "reduce_envelope", "reduce_bill" then "Reduzir #{candidate.name} para #{money(new_amount)}"
      when "pause_bill" then "Pausar #{candidate.name}"
      when "defer_one_off" then "Adiar #{candidate.name} para #{I18n.l(candidate.to_month, format: '%b/%y')}"
      end
    end

    def summary
      month = forecast.current
      <<~TEXT.strip
        Falta fechar: #{gap.to_f.round(2)} #{forecast.currency} em #{month.month.strftime('%Y-%m')}.
        Entradas do mês: #{month.income.to_f.round(2)}. Saídas: #{month.expenses.to_f.round(2)}.
        Grupos de saída: #{month.expense_groups.map { |g| "#{g.name} #{g.total.to_f.round(2)}" }.join('; ')}.
        #{context}
      TEXT
    end

    def money(amount)
      Folego::Money.format(amount, forecast.currency)
    end
end
