require "test_helper"

class Telegram::RelayReplyJobTest < ActiveJob::TestCase
  include TelegramTestHelper

  setup do
    @user = users(:family_admin)
    @link = link_telegram(@user)
  end

  test "sends the assistant's answer to the chat that asked, as Telegram HTML" do
    sent = stub_telegram
    question = @link.ask_assistant!("quanto gastei?")
    question.chat.messages.create!(type: "AssistantMessage", content: "Você gastou **R$ 120** & mais.", ai_model: "x", status: "complete")

    with_telegram_env { Telegram::RelayReplyJob.perform_now(question) }

    method, params = sent.sole
    assert_equal "sendMessage", method
    assert_equal 4242, params["chat_id"]
    assert_equal "Você gastou <b>R$ 120</b> &amp; mais.", params["text"]
  end

  test "the assistant job relays only chats a Telegram link started" do
    question = @link.ask_assistant!("quanto gastei?")
    other = @user.chats.start!("oi", model: nil).messages.find_by(type: "UserMessage")

    assert_enqueued_with(job: Telegram::RelayReplyJob, args: [ question ]) { Telegram::RelayReplyJob.relay_later(question) }
    assert_no_enqueued_jobs(only: Telegram::RelayReplyJob) { Telegram::RelayReplyJob.relay_later(other) }
  end
end
