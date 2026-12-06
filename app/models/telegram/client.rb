# A thin client for the Telegram Bot API. Every method returns the API's `result` or raises
# Telegram::Client::Error. The token is part of every URL, so error messages are scrubbed of it
# before anything can log them.
class Telegram::Client
  class Error < StandardError; end

  class ApiError < Error
    attr_reader :status, :description

    def initialize(description, status: nil)
      @status, @description = status, description
      super("Telegram API error#{" #{status}" if status}: #{description}")
    end
  end

  TIMEOUT = 15
  # Telegram's own limit for files a bot can download.
  MAX_DOWNLOAD_BYTES = 20.megabytes
  MAX_TEXT = 4096

  def initialize(token)
    raise Error, "TELEGRAM_BOT_TOKEN is not set" if token.blank?

    @token = token
  end

  def send_message(chat_id:, text:, reply_markup: nil, parse_mode: "HTML")
    call("sendMessage", chat_id:, text: text.to_s.truncate(MAX_TEXT), parse_mode:, reply_markup:,
                        link_preview_options: { is_disabled: true })
  end

  def edit_message_text(chat_id:, message_id:, text:, reply_markup: nil, parse_mode: "HTML")
    call("editMessageText", chat_id:, message_id:, text: text.to_s.truncate(MAX_TEXT), parse_mode:, reply_markup:)
  end

  def edit_message_reply_markup(chat_id:, message_id:, reply_markup: nil)
    call("editMessageReplyMarkup", chat_id:, message_id:, reply_markup:)
  end

  def answer_callback_query(callback_query_id:, text: nil)
    call("answerCallbackQuery", callback_query_id:, text:)
  end

  def send_chat_action(chat_id:, action: "typing")
    call("sendChatAction", chat_id:, action:)
  end

  def get_me = call("getMe")

  def get_webhook_info = call("getWebhookInfo")

  def set_webhook(url:, secret_token:)
    call("setWebhook", url:, secret_token:, allowed_updates: %w[message callback_query])
  end

  # The bytes of a file a user sent.
  def download_file(file_id)
    file = call("getFile", file_id:)
    raise Error, "file too large" if file["file_size"].to_i > MAX_DOWNLOAD_BYTES

    response = connection.get("/file/bot#{@token}/#{file.fetch("file_path")}")
    raise ApiError.new("file download failed", status: response.status) unless response.success?
    raise Error, "file too large" if response.body.bytesize > MAX_DOWNLOAD_BYTES

    response.body
  rescue Faraday::Error => error
    raise Error, scrub(error.message)
  end

  private
    def call(method, **params)
      response = connection.post("/bot#{@token}/#{method}") do |request|
        request.headers["Content-Type"] = "application/json"
        request.body = params.compact.to_json
      end
      body = JSON.parse(response.body.presence || "{}")
      raise ApiError.new(scrub(body["description"].presence || "HTTP #{response.status}"), status: response.status) unless body["ok"]

      body["result"]
    rescue Faraday::Error, JSON::ParserError => error
      raise Error, scrub(error.message)
    end

    def connection
      @connection ||= Faraday.new(url: Telegram::API_BASE) do |faraday|
        faraday.options.timeout = TIMEOUT
        faraday.options.open_timeout = 5
      end
    end

    def scrub(message) = message.to_s.gsub(@token, "[TOKEN]")
end
