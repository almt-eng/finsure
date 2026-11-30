# A one-off amount planned for a single month: a yearly bonus, a trip,
# an early payoff. Amounts are always positive; `kind` says which way.
class Folego::PlannedEntry < ApplicationRecord
  KINDS = %w[income expense].freeze
  SOURCES = %w[manual import adjustment].freeze

  belongs_to :family
  belongs_to :category, optional: true

  validates :name, presence: true
  validates :amount, numericality: { greater_than: 0 }
  validates :kind, inclusion: { in: KINDS }
  validates :source, inclusion: { in: SOURCES }
  validates :month, presence: true

  before_validation :normalize_month

  scope :in_month, ->(month) { where(month: month.beginning_of_month) }

  def income?
    kind == "income"
  end

  private
    def normalize_month
      self.month = month.beginning_of_month if month.present?
    end
end
