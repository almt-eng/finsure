# A concrete change proposed to close the monthly gap. Applying it edits the
# real data (the recurring series, the envelope, the one-off entry) so every
# screen and notification sees the same numbers; the previous state is kept
# in `params["previous"]` so it can be undone. The monthly impact is always
# computed here, never taken from the AI.
class Folego::Adjustment < ApplicationRecord
  KINDS = %w[reduce_bill pause_bill reduce_envelope defer_one_off].freeze
  STATUSES = %w[proposed applied dismissed undone expired].freeze
  SOURCES = %w[ai rules pace method].freeze
  TARGET_TYPES = %w[RecurringTransaction Folego::SpendingEnvelope Folego::PlannedEntry].freeze

  class NotApplicable < StandardError; end

  belongs_to :family
  belongs_to :target, polymorphic: true, optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :source, inclusion: { in: SOURCES }
  validates :target_type, inclusion: { in: TARGET_TYPES }
  validates :title, presence: true

  scope :proposed, -> { where(status: "proposed") }
  scope :applied, -> { where(status: "applied") }
  scope :visible, -> { where(status: %w[proposed applied]).order(Arel.sql("CASE status WHEN 'proposed' THEN 0 ELSE 1 END"), monthly_impact: :desc) }

  STATUSES.each do |name|
    define_method(:"#{name}?") { status == name }
  end

  def new_amount
    params["new_amount"]&.to_d
  end

  def to_month
    params["to_month"].presence && Date.parse(params["to_month"])
  end

  # Builds an unsaved adjustment with its impact computed from the target.
  def self.build_for(family:, kind:, target:, source:, title:, rationale: nil, new_amount: nil, to_month: nil)
    adjustment = family.folego_adjustments.new(kind: kind, target: target, source: source, title: title, rationale: rationale)
    adjustment.params = { "new_amount" => new_amount&.to_d&.round(2)&.to_s, "to_month" => to_month&.iso8601 }.compact
    adjustment.monthly_impact = adjustment.computed_impact
    adjustment
  end

  def computed_impact
    case kind
    when "reduce_bill" then [ target.amount.abs - new_amount.to_d, 0 ].max
    when "pause_bill" then target.amount.abs
    when "reduce_envelope" then [ target.monthly_amount - new_amount.to_d, 0 ].max
    when "defer_one_off" then target.amount
    end.to_d.round(2)
  end

  def apply!(reason: nil)
    raise NotApplicable, "Este ajuste não está mais pendente." unless proposed?
    raise NotApplicable, "O item deste ajuste não existe mais." if target.nil?

    transaction do
      params["previous"] = snapshot_target
      change_target!
      update!(status: "applied", applied_at: Time.current)
      Folego::Plan.for(family).record_version!(reason || "Ajuste aplicado: #{title}")
    end
  end

  def undo!
    raise NotApplicable, "Só dá para desfazer um ajuste aplicado." unless applied?
    raise NotApplicable, "O item deste ajuste não existe mais." if target.nil?

    transaction do
      restore_target!
      update!(status: "undone")
      Folego::Plan.for(family).record_version!("Ajuste desfeito: #{title}")
    end
  end

  def dismiss!
    update!(status: "dismissed") if proposed?
  end

  private
    def snapshot_target
      case kind
      when "reduce_bill" then { "amount" => target.amount.to_s }
      when "pause_bill" then { "status" => target.status }
      when "reduce_envelope" then { "monthly_amount" => target.monthly_amount.to_s }
      when "defer_one_off" then { "month" => target.month.iso8601 }
      end
    end

    def change_target!
      case kind
      when "reduce_bill"
        # Keeps the series' sign: income is stored negative, bills positive.
        target.update!(amount: new_amount * (target.amount.negative? ? -1 : 1))
      when "pause_bill"
        target.update!(status: "paused")
      when "reduce_envelope"
        target.update!(monthly_amount: new_amount)
      when "defer_one_off"
        target.update!(month: to_month)
      end
    end

    def restore_target!
      previous = params.fetch("previous")
      case kind
      when "reduce_bill" then target.update!(amount: previous["amount"].to_d)
      when "pause_bill" then target.update!(status: previous["status"])
      when "reduce_envelope" then target.update!(monthly_amount: previous["monthly_amount"].to_d)
      when "defer_one_off" then target.update!(month: Date.parse(previous["month"]))
      end
    end
end
