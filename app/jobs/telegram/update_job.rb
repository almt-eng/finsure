# Processes one update Telegram posted to the webhook, off the web request so Telegram gets its
# 200 at once and never retries a slow answer.
class Telegram::UpdateJob < ApplicationJob
  queue_as :high_priority

  def perform(update)
    Telegram::Bot.new(update).process
  rescue Telegram::Client::Error => error
    # Telegram refused a reply (the user blocked the bot, a stale button): nothing to retry.
    DebugLogEntry.capture(category: "telegram", level: "warn", message: "Telegram reply failed",
                          source: self.class.name, metadata: { error_class: error.class.name, error_message: error.message.truncate(300) })
  end
end
