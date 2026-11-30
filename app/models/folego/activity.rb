# One task of the week in the journey ("import this week's statement",
# "ask the bank for the payoff balance"). Generated idempotently per week by
# Folego::WeeklyActivities; the user ticks them off.
class Folego::Activity < ApplicationRecord
  belongs_to :family

  validates :week_start, :key, :title, presence: true

  scope :for_week, ->(week_start) { where(week_start: week_start).order(:created_at) }

  def self.week_start_for(date = Date.current)
    date.beginning_of_week(:monday)
  end

  def done?
    done_at.present?
  end

  def toggle!
    update!(done_at: done? ? nil : Time.current)
  end
end
