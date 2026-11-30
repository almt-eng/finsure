# Fôlego planner associations on Family (fork-only).
module Family::FolegoPlannable
  extend ActiveSupport::Concern

  included do
    has_many :folego_spending_envelopes, class_name: "Folego::SpendingEnvelope", dependent: :destroy
    has_many :folego_planned_entries, class_name: "Folego::PlannedEntry", dependent: :destroy
    has_many :folego_spreadsheet_imports, class_name: "Folego::SpreadsheetImport", dependent: :destroy
    has_one :folego_plan, class_name: "Folego::Plan", dependent: :destroy
    has_many :folego_plan_versions, class_name: "Folego::PlanVersion", dependent: :destroy
    has_many :folego_adjustments, class_name: "Folego::Adjustment", dependent: :destroy
    has_many :folego_activities, class_name: "Folego::Activity", dependent: :destroy
  end
end
