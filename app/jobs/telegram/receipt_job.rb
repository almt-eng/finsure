# Reads a receipt photo or PDF sent to the bot with the family's vision model and logs it like a
# typed expense. A model call, so it runs on extract_pdf's AI queue.
class Telegram::ReceiptJob < ApplicationJob
  queue_as { Ai::Routes.queue_for(:extract_pdf) }

  def perform(link, file_id, content_type, message_id)
    return unless link.linked? && link.usable?

    @link = link
    link.as_user do
      Ai::CallContext.job("telegram_receipt:#{link.id}:#{message_id}") { read_and_log(file_id, content_type, message_id) }
    end
  rescue Telegram::Client::Error, DocumentFile::Error => error
    capture(error)
    notify(I18n.t("telegram.receipt.unreadable"))
  end

  private
    attr_reader :link

    def read_and_log(file_id, content_type, message_id)
      unless Ai.available?(:extract_pdf, family: link.family, user: link.user)
        return notify(I18n.t("telegram.receipt.ai_unavailable"))
      end

      attachment = attachment_for(Telegram.client.download_file(file_id), content_type)
      generation = Ai::Generations::ReadReceipt.new(attachment:, categories: link.family.categories.alphabetically.pluck(:name),
                                                    today: Date.current, family: link.family, user: link.user)
      result = generation.call
      return failed(result.error) unless result.success?

      value = result.value
      amount = value[:total].present? ? BigDecimal(value[:total].to_s) : nil
      return notify(I18n.t("telegram.receipt.unreadable")) unless amount&.positive?

      logged = Telegram::Expense.new(link).log(amount:, name: value[:merchant].to_s.squish, date: receipt_date(value[:date]), kind: :expense,
                                               category_name: value[:category_name], source_id: "#{link.chat_id}:#{message_id}")
      if logged.is_a?(Telegram::Expense::Logged)
        Telegram.client.send_message(chat_id: link.chat_id, text: logged.text, reply_markup: logged.reply_markup)
      else
        notify(I18n.t("telegram.expense.#{logged}"))
      end
    end

    def attachment_for(data, content_type)
      if content_type == "application/pdf"
        Ai::Attachment.pdf(data, filename: "receipt.pdf")
      else
        Ai::Attachment.new(filename: "receipt.jpg", content_type: DocumentFile::ImageCleaner::CONTENT_TYPE,
                           data: DocumentFile::ImageCleaner.call(data, content_type:))
      end
    end

    # A printed date in the last year, never one in the future; otherwise today.
    def receipt_date(raw)
      date = Date.iso8601(raw.to_s)
      date.between?(Date.current - 1.year, Date.current) ? date : Date.current
    rescue Date::Error
      Date.current
    end

    def failed(error)
      capture(error)
      notify(I18n.t("telegram.receipt.unreadable"))
    end

    def capture(error)
      DebugLogEntry.capture(category: "telegram", level: "warn", message: "Telegram receipt not read", source: self.class.name,
                            family: link&.family, user: link&.user,
                            metadata: { error_class: error.class.name, error_message: error.message.to_s.truncate(300) })
    end

    def notify(text)
      Telegram.client.send_message(chat_id: link.chat_id, text:) if link&.chat_id
    rescue Telegram::Client::Error
      nil
    end
end
