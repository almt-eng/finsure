require "test_helper"

class Telegram::ReminderJobTest < ActiveJob::TestCase
  include TelegramTestHelper

  setup do
    @user = users(:family_admin)
    @user.family.update!(timezone: "America/Sao_Paulo")
    @link = link_telegram(@user, reminder_time: "21:00")
    @evening = ActiveSupport::TimeZone["America/Sao_Paulo"].local(2027, 1, 15, 21, 10)
  end

  test "nudges once a day after the chosen time when nothing was logged" do
    sent = stub_telegram

    travel_to @evening do
      with_telegram_env do
        Telegram::ReminderJob.perform_now
        Telegram::ReminderJob.perform_now
      end
    end

    assert_match "ainda não tem nenhum gasto", sent_texts(sent).sole
    assert_equal Date.new(2027, 1, 15), @link.reload.last_reminded_on
  end

  test "stays quiet when something was logged today, or before the time" do
    sent = stub_telegram

    travel_to @evening - 1.hour do
      with_telegram_env { Telegram::ReminderJob.perform_now }
    end
    travel_to @evening do
      accounts(:depository).entries.create!(name: "Café", date: Date.current, amount: 8, currency: "USD", entryable: Transaction.new)
      with_telegram_env { Telegram::ReminderJob.perform_now }
    end

    assert_empty sent
  end

  test "sends nothing to users who turned preview features off" do
    sent = stub_telegram
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    travel_to(@evening) { with_telegram_env { Telegram::ReminderJob.perform_now } }

    assert_empty sent
  end
end
