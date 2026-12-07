# Fôlego (fork-only): acts on the plan from chat or MCP. Proposes adjustments
# (the app computes every impact; the AI only picks), simulates one without
# saving, applies/undoes/dismisses a proposal, and chooses the method.
# Applying edits the real series and envelopes, exactly like the planner screen.
class Assistant::Function::ManagePlanAdjustments < Assistant::Function
  ACTIONS = %w[list propose simulate apply undo dismiss choose_method].freeze
  WRITE_ACTIONS = %w[propose apply undo dismiss choose_method].freeze

  class << self
    def name
      "manage_plan_adjustments"
    end

    def description
      <<~INSTRUCTIONS
        Act on the family's monthly plan (Fôlego planner) to close the monthly gap.
        Actions:
        - list: the adjustments proposed and applied, plus the candidates the app can apply (with candidate_id and impact).
        - propose: replace pending proposals with up to 3 new ones that close the gap.
        - simulate: what the month would look like with a candidate (candidate_id, optional new_amount), nothing saved.
        - apply / undo / dismiss: act on an adjustment by adjustment_id. Apply changes the real bills and envelopes
          (undo restores them). Only apply when the user explicitly asked for it.
        - choose_method: method_key weekly_envelopes, targeted_cut or debt_attack.
        Impacts are monthly amounts in the family currency, computed by the app.
      INSTRUCTIONS
    end
  end

  def strict_mode?
    false
  end

  def params_schema
    build_schema(
      required: [ "action" ],
      properties: {
        action: { type: "string", enum: ACTIONS },
        adjustment_id: { type: "string", description: "For apply, undo and dismiss." },
        candidate_id: { type: "string", description: "For simulate, from the list action." },
        new_amount: { type: "number", description: "For simulate on a reduce candidate." },
        method_key: { type: "string", enum: Folego::Plan::METHODS }
      }
    )
  end

  def call(params = {})
    return { error: "Guests cannot change the family plan" } if user.guest? && params["action"].to_s.in?(WRITE_ACTIONS)
    return { error: "No plan yet", hint: "Suggest importing the planning spreadsheet under Plan → Importar planilha." } if forecast.empty?

    case params["action"]
    when "list" then listing
    when "propose" then propose
    when "simulate" then simulate(params)
    when "apply", "undo", "dismiss" then act(params["action"], params["adjustment_id"])
    when "choose_method" then choose_method(params["method_key"])
    else { error: "Unknown action", hint: "Use one of: #{ACTIONS.join(', ')}." }
    end
  rescue Folego::Adjustment::NotApplicable, ArgumentError => e
    { error: e.message }
  end

  private
    def family
      user.family
    end

    def forecast
      @forecast ||= Folego::Forecast.new(family)
    end

    def listing
      {
        gap_current_month: forecast.gap.to_f,
        adjustments: family.folego_adjustments.visible.map { |a| serialize(a) },
        candidates: Folego::AdjustmentCandidates.new(family, forecast: forecast).call.map { |c|
          { candidate_id: c.id, kind: c.kind, name: c.name, current: c.current_amount.to_f, suggested: c.suggested_amount&.to_f,
            to_month: c.to_month&.strftime("%Y-%m"), monthly_impact: c.impact.to_f }
        }
      }
    end

    def propose
      advisor = Folego::AdjustmentAdvisor.new(family, user: user, forecast: forecast)
      picks = advisor.call
      { gap_current_month: forecast.gap.to_f, proposed: picks.map { |a| serialize(a) }, ai_error: advisor.error }.compact
    end

    def simulate(params)
      candidate = Folego::AdjustmentCandidates.new(family, forecast: forecast).find(params["candidate_id"].to_s)
      return { error: "Unknown candidate_id", hint: "Call this tool with action list to get candidate ids." } unless candidate

      amount = params["new_amount"].presence&.to_d || candidate.suggested_amount
      adjustment = Folego::Adjustment.build_for(family: family, kind: candidate.kind, target: candidate.target, source: "ai",
                                                title: candidate.name, new_amount: amount, to_month: candidate.to_month)
      net_after = forecast.current.net + adjustment.monthly_impact
      { candidate_id: candidate.id, monthly_impact: adjustment.monthly_impact.to_f, net_before: forecast.current.net.to_f,
        net_after: net_after.to_f, closes_month: net_after >= 0, saved: false }
    end

    def act(action, id)
      adjustment = family.folego_adjustments.find_by(id: id)
      return { error: "Unknown adjustment_id", hint: "Call this tool with action list." } unless adjustment

      adjustment.public_send(:"#{action}!")
      fresh = Folego::Forecast.new(family)
      { adjustment: serialize(adjustment.reload), plan_version: Folego::Plan.for(family).version,
        net_current_month: fresh.current.net.to_f, gap_current_month: fresh.gap.to_f }
    end

    def choose_method(key)
      Folego::Plan.for(family).choose_method!(key.to_s)
      { chosen_method: key, plan_version: Folego::Plan.for(family).version,
        proposed: family.folego_adjustments.proposed.map { |a| serialize(a) } }
    end

    def serialize(adjustment)
      { adjustment_id: adjustment.id, title: adjustment.title, kind: adjustment.kind, status: adjustment.status,
        monthly_impact: adjustment.monthly_impact.to_f, rationale: adjustment.rationale }
    end
end
