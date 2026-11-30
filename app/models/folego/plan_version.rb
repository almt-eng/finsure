class Folego::PlanVersion < ApplicationRecord
  belongs_to :family

  validates :number, :reason, presence: true

  scope :recent, -> { order(number: :desc) }

  def gap
    snapshot["gap"].to_d
  end
end
