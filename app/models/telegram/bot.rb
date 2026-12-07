# Handles one Telegram update (Telegram::UpdateJob). Only private chats are served, and every
# action runs as the user the chat is linked to: a chat with no link can only link itself.
#
#   /start <token>   link this chat (the token comes from Settings → Telegram)
#   /hoje, /mes      what was spent today / this month
#   /lembrete HH:MM  daily reminder (or "off")
#   /ajuda           help
#   /desvincular     unlink this chat
#   a photo or file  read as a receipt (Telegram::ReceiptJob)
#   "uber 23"        logged as an expense (Telegram::ExpenseParser)
#   anything else    asked of the assistant, answered by Telegram::RelayReplyJob
class Telegram::Bot
  RECEIPT_TYPES = (DocumentFile::ImageCleaner::LOADERS.keys + [ "application/pdf" ]).freeze

  def initialize(update, client: Telegram.client)
    @update, @client = update.to_h.deep_stringify_keys, client
  end

  def process
    if (callback = @update["callback_query"])
      handle_callback(callback)
    elsif (message = @update["message"])
      handle_message(message)
    end
  end

  private
    attr_reader :client

    def handle_message(message)
      chat = message["chat"].to_h
      return unless chat["type"] == "private"

      @chat_id = chat["id"]
      text = message["text"].to_s.strip
      command, argument = parse_command(text)

      return start(argument, message) if command == "start"

      link = TelegramLink.for_chat(@chat_id)
      return with_guest_locale(message) { reply(I18n.t("telegram.not_linked")) } unless link

      link.as_user do
        @link = link
        next reply(I18n.t("telegram.preview_off")) unless link.usable?

        command ? run_command(command, argument) : handle_content(message, text)
      end
    end

    def handle_content(message, text)
      if (file = receipt_file(message))
        reply(I18n.t("telegram.receipt.reading"))
        Telegram::ReceiptJob.perform_later(@link, file[:file_id], file[:content_type], message["message_id"])
      elsif text.blank?
        reply(I18n.t("telegram.unsupported"))
      elsif (parsed = Telegram::ExpenseParser.parse(text))
        log_expense(parsed, text, message)
      else
        ask_assistant(text)
      end
    end

    def run_command(command, argument)
      case command
      when "hoje", "today" then reply(Telegram::Summary.new(@link).today)
      when "mes", "mês", "month" then reply(Telegram::Summary.new(@link).month)
      when "lembrete", "reminder" then set_reminder(argument)
      when "desvincular", "unlink"
        @link.unlink!
        reply(I18n.t("telegram.unlinked"))
      else reply(I18n.t("telegram.help"))
      end
    end

    def start(token, message)
      with_guest_locale(message) do
        existing = TelegramLink.for_chat(@chat_id)
        next reply(I18n.t("telegram.help")) if token.blank? && existing
        next reply(I18n.t("telegram.start_without_token")) if token.blank?

        status, link = TelegramLink.claim(token, chat_id: @chat_id, username: message.dig("from", "username"))
        case status
        when :linked then link.as_user { reply(I18n.t("telegram.linked", name: ERB::Util.h(link.user.first_name.presence || link.user.email)) + "\n\n" + I18n.t("telegram.help")) }
        when :chat_taken then reply(I18n.t("telegram.chat_taken"))
        else reply(I18n.t("telegram.invalid_token"))
        end
      end
    end

    def log_expense(parsed, text, message)
      result = Telegram::Expense.new(@link).log(amount: parsed.amount, name: parsed.name, date: parsed.date, kind: parsed.kind,
                                                text:, source_id: "#{@chat_id}:#{message["message_id"]}")
      if result.is_a?(Telegram::Expense::Logged)
        reply(result.text, reply_markup: result.reply_markup)
      else
        reply(I18n.t("telegram.expense.#{result}"))
      end
    end

    def ask_assistant(text)
      user = @link.user
      return reply(I18n.t("telegram.assistant_off")) unless user.ai_enabled? && user.family.assistant_enabled?

      client.send_chat_action(chat_id: @chat_id)
      @link.ask_assistant!(text)
    end

    def set_reminder(argument)
      value = argument.to_s.strip.downcase
      if value.in?(%w[off desligar desligado nao não])
        @link.update!(reminder_time: nil)
        return reply(I18n.t("telegram.reminder.off"))
      end

      match = value.match(/\A(\d{1,2})(?:[:h](\d{2}))?h?\z/)
      time = match && format("%02d:%02d", match[1].to_i, match[2].to_i)
      if time && @link.update(reminder_time: time)
        reply(I18n.t("telegram.reminder.set", time:))
      else
        reply(I18n.t("telegram.reminder.usage"))
      end
    end

    def handle_callback(callback)
      @chat_id = callback.dig("message", "chat", "id")
      message_id = callback.dig("message", "message_id")
      link = TelegramLink.for_chat(@chat_id)
      data = Telegram::CallbackData.parse(callback["data"])

      unless link&.usable? && data
        return client.answer_callback_query(callback_query_id: callback["id"], text: I18n.t("telegram.not_linked", locale: link&.locale || TelegramLink::FALLBACK_LOCALE).truncate(190))
      end

      link.as_user do
        @link = link
        answer = handle_action(data, message_id)
        client.answer_callback_query(callback_query_id: callback["id"], text: answer)
      end
    end

    # Returns the toast text, or nil.
    def handle_action(data, message_id)
      expense = Telegram::Expense.new(@link)
      transaction = expense.find_transaction(data.transaction_id)
      unless transaction
        client.edit_message_reply_markup(chat_id: @chat_id, message_id:)
        return I18n.t("telegram.expense.gone")
      end

      case data.action
      when "ok"
        client.edit_message_text(chat_id: @chat_id, message_id:, text: expense.summary(transaction, status: :confirmed))
        I18n.t("telegram.expense.confirmed_toast")
      when "undo"
        text = expense.undo(transaction)
        return I18n.t("telegram.expense.failed") unless text

        client.edit_message_text(chat_id: @chat_id, message_id:, text:)
        I18n.t("telegram.expense.undone_toast")
      when "cat"
        client.edit_message_reply_markup(chat_id: @chat_id, message_id:, reply_markup: expense.category_keyboard(transaction))
        nil
      when "set"
        return I18n.t("telegram.expense.failed") unless @link.family.categories.exists?(id: data.category_id) && expense.set_category(transaction, data.category_id)

        transaction.reload
        client.edit_message_text(chat_id: @chat_id, message_id:, text: expense.summary(transaction), reply_markup: expense.main_keyboard(transaction))
        I18n.t("telegram.expense.category_set", category: transaction.category&.name)
      when "back"
        client.edit_message_reply_markup(chat_id: @chat_id, message_id:, reply_markup: expense.main_keyboard(transaction))
        nil
      end
    end

    def receipt_file(message)
      if (photos = message["photo"]).present?
        { file_id: photos.max_by { _1["file_size"].to_i }["file_id"], content_type: "image/jpeg" }
      elsif (document = message["document"]) && RECEIPT_TYPES.include?(document["mime_type"])
        { file_id: document["file_id"], content_type: document["mime_type"] }
      end
    end

    # "/hoje", "/start abc", "/mes@MyBot" → ["hoje", nil], ["start", "abc"], ["mes", nil]
    def parse_command(text)
      return unless text.start_with?("/")

      command, argument = text.split(/\s+/, 2)
      [ command.delete_prefix("/").split("@").first.downcase, argument ]
    end

    # Before a chat is linked there's no user to take a language from: Portuguese for anyone whose
    # Telegram is in Portuguese, else English.
    def with_guest_locale(message, &block)
      locale = message.dig("from", "language_code").to_s.start_with?("pt") ? TelegramLink::FALLBACK_LOCALE : :en
      I18n.with_locale(locale, &block)
    end

    def reply(text, reply_markup: nil)
      client.send_message(chat_id: @chat_id, text:, reply_markup:)
    end
end
