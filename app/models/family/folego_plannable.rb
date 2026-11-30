# Fôlego planner associations on Family (fork-only).
module Family::FolegoPlannable
  extend ActiveSupport::Concern

  included do
    has_many :folego_spending_envelopes, class_name: "Folego::SpendingEnvelope", dependent: :destroy
    has_many :folego_planned_entries, class_name: "Folego::PlannedEntry", dependent: :destroy
    has_many :folego_spreadsheet_imports, class_name: "Folego::SpreadsheetImport", dependent: :destroy
  end
end
