# The family's plan to close the monthly gap: the method it follows and a
# version counter. Every change that moves the numbers (an import, a method
# choice, an adjustment applied or undone) records a numbered version with the
# reason and a snapshot of the result, so the user can see how the plan evolved.
class Folego::Plan < ApplicationRecord
  METHODS = %w[weekly_envelopes targeted_cut debt_attack].freeze
  ADJUSTMENT_STATUSES = %w[idle processing failed].freeze

  belongs_to :family

  validates :method_key, inclusion: { in: METHODS }, allow_nil: true
  validates :adjustments_status, inclusion: { in: ADJUSTMENT_STATUSES }

  def self.for(family)
    family.folego_plan || family.create_folego_plan!
  rescue ActiveRecord::RecordNotUnique
    family.reload.folego_plan
  end

  def record_version!(reason, forecast: Folego::Forecast.new(family))
    with_lock do
      self.version += 1
      save!
      family.folego_plan_versions.create!(
        number: version,
        reason: reason.to_s.truncate(240),
        method_key: method_key,
        snapshot: {
          gap: forecast.gap.to_f.round(2),
          net: forecast.current.net.to_f.round(2),
          first_positive_month: forecast.first_positive_month&.iso8601,
          cumulative_12m: forecast.months.last.cumulative.to_f.round(2)
        }
      )
    end
  end

  # Picking the targeted cut turns its cuts into proposed adjustments,
  # replacing whatever was pending, so the user applies them one by one.
  def choose_method!(key, methods: Folego::Methods.new(family))
    option = methods.find(key)
    raise ArgumentError, "unknown method #{key}" unless option&.available

    transaction do
      if option.adjustments.any?
        family.folego_adjustments.proposed.update_all(status: "expired", updated_at: Time.current)
        option.adjustments.each(&:save!)
      end
      update!(method_key: key)
      record_version!("Método escolhido: #{option.title}")
    end
  end

  # A job that never ran (worker down) must not leave the page polling forever.
  PROCESSING_TIMEOUT = 3.minutes

  def adjustments_processing?
    adjustments_status == "processing" && updated_at > PROCESSING_TIMEOUT.ago
  end

  # The gap the plan started from: the first version's snapshot, or today's
  # gap when no version exists yet. Drives the "close the month" goal.
  def initial_gap
    first = family.folego_plan_versions.order(:number).first
    first ? first.snapshot["gap"].to_d : nil
  end
end
