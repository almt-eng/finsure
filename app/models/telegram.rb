# The Telegram bot: log expenses and talk to the assistant from a Telegram chat. Each chat is
# linked to exactly one user (TelegramLink) and everything it does runs as that user, in that
# user's family. The bot token and the webhook secret come from the environment, never from
# the database, so they stay out of backups and the admin UI.
module Telegram
  API_BASE = "https://api.telegram.org".freeze

  module_function

  def bot_token = ENV["TELEGRAM_BOT_TOKEN"].presence

  def webhook_secret = ENV["TELEGRAM_WEBHOOK_SECRET"].presence

  def configured? = bot_token.present? && webhook_secret.present?

  def client = Telegram::Client.new(bot_token)

  # Where Telegram posts updates: APP_DOMAIN, with or without a scheme.
  def webhook_url
    domain = ENV["APP_DOMAIN"].to_s.strip.sub(%r{\Ahttps?://}i, "").chomp("/")
    domain.present? ? "https://#{domain}/webhooks/telegram" : nil
  end

  # The bot's @username, for t.me deep links: TELEGRAM_BOT_USERNAME, else asked of Telegram once a day.
  def bot_username
    ENV["TELEGRAM_BOT_USERNAME"].presence&.delete_prefix("@") || fetch_bot_username
  end

  # Registers the webhook with Telegram. Raises Telegram::Client::Error.
  def register_webhook!
    raise Telegram::Client::Error, "APP_DOMAIN is not set" if webhook_url.blank?
    raise Telegram::Client::Error, "TELEGRAM_WEBHOOK_SECRET is not set" if webhook_secret.blank?

    client.set_webhook(url: webhook_url, secret_token: webhook_secret)
  end

  def fetch_bot_username
    return unless bot_token

    Rails.cache.fetch("telegram:bot_username", expires_in: 1.day, skip_nil: true) { client.get_me["username"] }
  rescue Telegram::Client::Error
    nil
  end
end
