# Asks the advisor for fresh adjustments in the background (the AI call can
# take a few seconds) and flips the plan's status so the page stops polling.
class Folego::ProposeAdjustmentsJob < ApplicationJob
  # User-started prompt work, like statement extraction.
  queue_as { Ai::Routes::QUEUES.fetch(:prompt) }

  def perform(family, user: nil, source: "ai")
    plan = Folego::Plan.for(family)
    advisor = source == "pace" ? Folego::MonthTracker.new(family, user: user).pace_advisor : Folego::AdjustmentAdvisor.new(family, user: user)
    advisor.call
    plan.update!(adjustments_status: "idle", adjustments_error: advisor.error)
  rescue => e
    plan&.update!(adjustments_status: "failed", adjustments_error: e.message.truncate(300))
    raise
  end
end
