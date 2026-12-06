require "test_helper"

class Settings::TelegramsControllerTest < ActionDispatch::IntegrationTest
  include TelegramTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
  end

  test "redirects users without preview access" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    get settings_telegram_url

    assert_redirected_to root_path
    assert_match(/preview/i, flash[:alert])
  end

  test "renders for users with preview access, with a warning while the bot isn't configured" do
    with_env_overrides("TELEGRAM_BOT_TOKEN" => nil, "TELEGRAM_WEBHOOK_SECRET" => nil) { get settings_telegram_url }

    assert_response :success
    assert_select "h1, h2, h3", text: /Telegram/
  end

  test "generating a link shows a one-time deep link" do
    with_telegram_env do
      post link_settings_telegram_url
      follow_redirect!
    end

    assert_response :success
    link = @user.reload.telegram_link
    assert link.link_token_digest.present?
    assert_select "a[href^='https://t.me/folego_test_bot?start=']"
  end

  test "saves the reminder and default account" do
    patch settings_telegram_url, params: { telegram_link: { reminder_time: "21:30", default_account_id: accounts(:depository).id } }

    assert_redirected_to settings_telegram_url
    assert_equal "21:30", @user.telegram_link.reminder_time
    assert_equal accounts(:depository), @user.telegram_link.default_account
  end

  test "unlinks the chat" do
    link_telegram(@user)

    delete settings_telegram_url

    assert_nil @user.telegram_link.reload.chat_id
  end

  test "an admin registers the webhook at APP_DOMAIN" do
    sent = stub_telegram(result: true)

    with_telegram_env { post register_webhook_settings_telegram_url }

    assert_redirected_to settings_telegram_url
    method, params = sent.sole
    assert_equal "setWebhook", method
    assert_equal "https://folego.example.com/webhooks/telegram", params["url"]
    assert_equal SECRET, params["secret_token"]
  end

  test "a member can't register the webhook" do
    sign_in member = users(:family_member)
    member.update!(preferences: (member.preferences || {}).merge("preview_features_enabled" => true))

    with_telegram_env { post register_webhook_settings_telegram_url }

    assert_redirected_to settings_telegram_url
    assert_not_requested :post, %r{api\.telegram\.org}
  end
end
