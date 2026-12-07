# Picks, from the candidate adjustments the planner built, the few that close a family's
# monthly gap, with a title and a short reason for each. It plans the family's bills and
# budget at a person's request, so it runs on `bill_setup`'s routes under that person's AI
# switch, always with its own prompt: those routes name the bill-setup prompts.
# Folego::AdjustmentAdvisor checks every pick against its candidates and bounds the amounts.
class Ai::Generations::ProposePlanAdjustments < Ai::Generation
  feature :bill_setup
  prompt "propose_plan_adjustments", fixed: true
  schema_name "plan_adjustments"

  MAX = 3

  SCHEMA = {
    type: "object",
    properties: {
      adjustments: {
        type: "array",
        items: {
          type: "object",
          properties: {
            candidate_id: { type: "string" },
            new_amount: { type: %w[number null] },
            title: { type: "string" },
            rationale: { type: "string" }
          },
          required: %w[candidate_id new_amount title rationale],
          additionalProperties: false
        }
      }
    },
    required: %w[adjustments],
    additionalProperties: false
  }.freeze
  schema SCHEMA

  # summary: the gap, the month's totals and any extra context, as text;
  # candidates: one line per candidate (id | kind | name | current | suggested | impact).
  def initialize(summary:, candidates:, family:, user: nil)
    super(family:, user:)
    @summary, @candidates = summary, candidates
  end

  def prompt_locals = { summary: @summary, candidates: @candidates, max: MAX }
end
