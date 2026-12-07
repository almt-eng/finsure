# Every half hour: nudges each linked user whose reminder time has passed today, in their own
# time zone, and who hasn't saved anything by hand yet today. Sends at most once a day.
class Telegram::ReminderJob < ApplicationJob
  queue_as :scheduled

  def perform
    return unless Telegram.configured?

    TelegramLink.linked.where.not(reminder_time: nil).includes(user: :family).find_each do |link|
      remind(link)
    rescue StandardError => error
      Rails.error.report(error, handled: true, context: { telegram_link_id: link.id })
    end
  end

  private
    def remind(link)
      return unless link.usable? && link.reminder_due?

      link.as_user do
        link.update!(last_reminded_on: Date.current)
        next if link.logged_today?

        Telegram.client.send_message(chat_id: link.chat_id, text: I18n.t("telegram.reminder.nudge"))
      end
    end
end
