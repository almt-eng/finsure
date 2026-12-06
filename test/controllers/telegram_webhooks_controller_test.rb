require "test_helper"

class TelegramWebhooksControllerTest < ActionDispatch::IntegrationTest
  include TelegramTestHelper

  def post_update(secret:, body: { update_id: 1, message: { text: "oi" } }.to_json, content_type: "application/json")
    headers = { "CONTENT_TYPE" => content_type }
    headers["X-Telegram-Bot-Api-Secret-Token"] = secret if secret
    post telegram_webhook_url, params: body, headers:
  end

  test "queues an update sent with the secret" do
    with_telegram_env do
      assert_enqueued_with(job: Telegram::UpdateJob) { post_update(secret: SECRET) }
    end
    assert_response :ok
  end

  test "refuses a missing or wrong secret" do
    with_telegram_env do
      assert_no_enqueued_jobs(only: Telegram::UpdateJob) do
        post_update(secret: nil)
        assert_response :unauthorized
        post_update(secret: "wrong")
        assert_response :unauthorized
      end
    end
  end

  test "is not there while the bot isn't configured" do
    with_env_overrides("TELEGRAM_BOT_TOKEN" => nil, "TELEGRAM_WEBHOOK_SECRET" => nil) do
      post_update(secret: "anything")
    end
    assert_response :not_found
  end

  test "rejects a body that isn't JSON" do
    with_telegram_env { post_update(secret: SECRET, body: "not json", content_type: "text/plain") }
    assert_response :bad_request
  end
end
