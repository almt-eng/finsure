namespace :telegram do
  desc "Register the Telegram webhook at https://APP_DOMAIN/webhooks/telegram"
  task set_webhook: :environment do
    Telegram.register_webhook!
    puts "Webhook registered: #{Telegram.webhook_url}"
  rescue Telegram::Client::Error => error
    abort "Couldn't register the webhook: #{error.message}"
  end

  desc "Show what Telegram knows about the webhook (URL, pending updates, last error)"
  task webhook_info: :environment do
    info = Telegram.client.get_webhook_info
    puts info.slice("url", "pending_update_count", "last_error_date", "last_error_message", "allowed_updates").to_yaml
  rescue Telegram::Client::Error => error
    abort "Couldn't read the webhook: #{error.message}"
  end
end
