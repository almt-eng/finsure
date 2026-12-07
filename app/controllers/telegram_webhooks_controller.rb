# Receives updates from Telegram. Telegram sends the secret given at setWebhook in the
# X-Telegram-Bot-Api-Secret-Token header; anything without it is refused before it's read.
class TelegramWebhooksController < ApplicationController
  skip_before_action :verify_authenticity_token
  skip_authentication

  MAX_BODY_BYTES = 1.megabyte

  def create
    return head :not_found unless Telegram.configured?
    return head :unauthorized unless valid_secret?
    return head :payload_too_large if request.content_length.to_i > MAX_BODY_BYTES

    update = JSON.parse(request.raw_post)
    Telegram::UpdateJob.perform_later(update.slice("update_id", "message", "callback_query")) if update.is_a?(Hash)
    head :ok
  rescue JSON::ParserError
    head :bad_request
  end

  private
    def valid_secret?
      given = request.headers["X-Telegram-Bot-Api-Secret-Token"].to_s
      given.present? && ActiveSupport::SecurityUtils.secure_compare(given, Telegram.webhook_secret)
    end
end
