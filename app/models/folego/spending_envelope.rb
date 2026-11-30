# A monthly spending budget for variable costs (groceries, fuel) that are
# not bills: they have no due date and no single payee to match against.
class Folego::SpendingEnvelope < ApplicationRecord
  belongs_to :family
  belongs_to :category, optional: true

  validates :name, presence: true
  validates :monthly_amount, numericality: { greater_than: 0 }
  validates :starts_on, presence: true
  validate :ends_after_start

  scope :active_in, ->(month) {
    first = month.beginning_of_month
    where("starts_on <= ?", first.end_of_month).where("ends_on IS NULL OR ends_on >= ?", first)
  }

  def active_in?(month)
    first = month.beginning_of_month
    starts_on <= first.end_of_month && (ends_on.nil? || ends_on >= first)
  end

  private
    def ends_after_start
      return if ends_on.blank? || starts_on.blank?

      errors.add(:ends_on, :invalid) if ends_on < starts_on
    end
end
