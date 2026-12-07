# Sends the assistant's answer to a question asked in Telegram back to the chat, once
# AssistantResponseJob has written it. Only chats a TelegramLink started are relayed.
class Telegram::RelayReplyJob < ApplicationJob
  queue_as :high_priority

  def self.relay_later(user_message)
    return unless user_message.is_a?(UserMessage)
    return unless TelegramLink.linked.exists?(assistant_chat_id: user_message.chat_id)

    perform_later(user_message)
  end

  def perform(user_message)
    chat = user_message.chat
    link = TelegramLink.linked.find_by(assistant_chat_id: chat.id)
    return unless link&.usable?

    link.as_user do
      replies = chat.messages.where(type: "AssistantMessage", status: "complete").where("created_at >= ?", user_message.created_at)
                    .ordered.pluck(:content).compact_blank
      text = replies.any? ? Telegram::Formatter.markdown_to_html(replies.join("\n\n")) : ERB::Util.h(chat.presentable_error_message || I18n.t("telegram.assistant_failed"))
      deliver(link, text)
    end
  end

  private
    def deliver(link, text)
      client = Telegram.client
      client.send_message(chat_id: link.chat_id, text:)
    rescue Telegram::Client::ApiError => error
      raise unless error.status == 400

      # Telegram refused the markup; the words still matter more than the formatting.
      client.send_message(chat_id: link.chat_id, text: Telegram::Formatter.plain(text), parse_mode: nil)
    end
end
