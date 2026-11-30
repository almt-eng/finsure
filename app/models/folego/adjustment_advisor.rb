# Proposes up to three adjustments to close a monthly gap. The app builds the
# candidates and computes every impact; the AI picks the combination that
# fits this family and writes a short reason for each. Without an AI provider,
# or when it fails, a greedy rule picks the biggest impacts instead, so the
# user always gets a proposal.
class Folego::AdjustmentAdvisor
  MAX = 3
  FUNCTION_NAME = "propose_adjustments".freeze
  RATIONALES = {
    "reduce_envelope" => "Gasto do dia a dia: é onde um ajuste depende só de você e aparece já neste mês.",
    "pause_bill" => "Assinatura que pode ficar pausada até o mês fechar no azul.",
    "reduce_bill" => "Conta fixa grande: vale pedir desconto, trocar de plano ou renegociar.",
    "defer_one_off" => "Gasto avulso que pode esperar um mês com folga."
  }.freeze

  INSTRUCTIONS = <<~PROMPT.freeze
    You help a Brazilian family close their monthly budget gap. You receive the gap, the plan summary and a list of
    candidate adjustments the app can apply (one per line: id | kind | name | current value | suggested value | impact).
    Pick at most #{MAX} candidates that together close the gap with the least pain for a family, and call #{FUNCTION_NAME}.
    Prefer variable spending and subscriptions before essential bills (health, school, rent); never pick more than needed.
    For reduce_envelope/reduce_bill you may set new_amount between 50% of the current value and the current value;
    otherwise leave it null to keep the suggested value. title: an imperative Portuguese sentence under 60 characters
    ("Reduzir Alimentação para R$ 2.700"). rationale: one or two short Portuguese sentences using the family's numbers.
    Never recommend financial products or investments.
  PROMPT

  def initialize(family, forecast: Folego::Forecast.new(family), gap: nil, source: "ai", context: nil)
    @family = family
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
    attr_reader :family, :forecast, :gap, :source, :context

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
      llm = Provider::Registry.preferred_llm_provider
      return nil unless llm

      response = llm.chat_response(
        prompt(candidates),
        model: llm.respond_to?(:default_model) ? llm.default_model.to_s : "",
        instructions: INSTRUCTIONS,
        functions: [ function_definition ],
        family: family
      )
      unless response.success?
        @error = response.error&.message
        return nil
      end

      request = Array(response.data.function_requests).find { |r| r.function_name == FUNCTION_NAME }
      args = JSON.parse(request&.function_args.presence || "{}")
      picks = Array(args["adjustments"]).filter_map { |raw| from_ai(raw, candidates) }.uniq(&:target).first(MAX)
      picks.presence
    rescue JSON::ParserError, StandardError => e
      @error = e.message
      nil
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

    def prompt(candidates)
      month = forecast.current
      <<~TEXT
        Falta fechar: #{gap.to_f.round(2)} #{forecast.currency} em #{month.month.strftime('%Y-%m')}.
        Entradas do mês: #{month.income.to_f.round(2)}. Saídas: #{month.expenses.to_f.round(2)}.
        Grupos de saída: #{month.expense_groups.map { |g| "#{g.name} #{g.total.to_f.round(2)}" }.join('; ')}.
        #{context}
        Candidatos:
        #{candidates.call.map(&:to_prompt_line).join("\n")}
      TEXT
    end

    def function_definition
      {
        name: FUNCTION_NAME,
        description: "Return the chosen adjustments to close the monthly gap.",
        params_schema: {
          type: "object",
          properties: {
            adjustments: {
              type: "array",
              items: {
                type: "object",
                properties: {
                  candidate_id: { type: "string" },
                  new_amount: { type: [ "number", "null" ] },
                  title: { type: "string" },
                  rationale: { type: "string" }
                },
                required: %w[candidate_id title rationale]
              }
            }
          },
          required: %w[adjustments]
        },
        strict: false
      }
    end

    def money(amount)
      Folego::Money.format(amount, forecast.currency)
    end
end
