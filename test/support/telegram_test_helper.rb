# Telegram's API stubbed with WebMock: every request is answered `ok` and recorded, so a test
# reads what the bot sent instead of calling Telegram.
module TelegramTestHelper
  TOKEN = "123456:TEST-TOKEN".freeze
  SECRET = "test-webhook-secret".freeze

  def with_telegram_env(&block)
    with_env_overrides("TELEGRAM_BOT_TOKEN" => TOKEN, "TELEGRAM_WEBHOOK_SECRET" => SECRET,
                       "TELEGRAM_BOT_USERNAME" => "folego_test_bot", "APP_DOMAIN" => "folego.example.com", &block)
  end

  # Stubs every Bot API method; returns the list of [method, params] sent.
  def stub_telegram(result: { "message_id" => 1 })
    sent = []
    stub_request(:post, %r{\Ahttps://api\.telegram\.org/bot#{Regexp.escape(TOKEN)}/\w+\z}).to_return do |request|
      sent << [ request.uri.path.split("/").last, JSON.parse(request.body) ]
      { status: 200, body: { ok: true, result: }.to_json, headers: { "Content-Type" => "application/json" } }
    end
    sent
  end

  def sent_texts(sent, method = "sendMessage") = sent.select { _1.first == method }.map { _1.last["text"] }

  def telegram_message(text: nil, chat_id: 4242, message_id: 10, **extra)
    { "update_id" => rand(1_000_000),
      "message" => { "message_id" => message_id, "chat" => { "id" => chat_id, "type" => "private" },
                     "from" => { "id" => chat_id, "username" => "bob", "language_code" => "pt-br" }, "text" => text }.compact.merge(extra.deep_stringify_keys) }
  end

  def telegram_callback(data, chat_id: 4242, message_id: 11)
    { "update_id" => rand(1_000_000),
      "callback_query" => { "id" => "cb1", "data" => data, "from" => { "id" => chat_id },
                            "message" => { "message_id" => message_id, "chat" => { "id" => chat_id, "type" => "private" } } } }
  end

  def link_telegram(user, chat_id: 4242, **attrs)
    user.update!(locale: "pt-BR", preferences: (user.preferences || {}).merge("preview_features_enabled" => true))
    TelegramLink.create!(user:, chat_id:, linked_at: Time.current, **attrs)
  end
end
