# One user's Telegram chat. A user has at most one link and a chat belongs to at most one user,
# so every message from a chat acts as exactly one person, in that person's family.
#
# Linking: the settings page issues a one-time token (only its digest is stored) that the user
# sends to the bot as `/start <token>`, usually through a t.me deep link. The first chat to send
# a valid, unexpired token claims the link, and the token is spent.
class TelegramLink < ApplicationRecord
  TOKEN_TTL = 15.minutes
  REMINDER_TIMES = (6..23).flat_map { |hour| [ format("%02d:00", hour), format("%02d:30", hour) ] }.freeze
  FALLBACK_LOCALE = :"pt-BR"

  belongs_to :user
  belongs_to :default_account, class_name: "Account", optional: true
  belongs_to :assistant_chat, class_name: "Chat", optional: true

  validates :user_id, uniqueness: true
  validates :chat_id, uniqueness: true, allow_nil: true
  validates :reminder_time, inclusion: { in: REMINDER_TIMES }, allow_nil: true
  validate :default_account_is_writable

  normalizes :reminder_time, with: ->(value) { value.presence }

  scope :linked, -> { where.not(chat_id: nil) }

  delegate :family, to: :user

  class << self
    def digest(token) = OpenSSL::Digest::SHA256.hexdigest(token.to_s)

    def for_chat(chat_id)
      return if chat_id.blank?

      linked.includes(user: :family).find_by(chat_id:)
    end

    # Links `chat_id` to the user whose token this is. Returns [:linked, link], [:invalid, nil]
    # for an unknown or expired token, or [:chat_taken, nil] when the chat already belongs to
    # another user.
    def claim(token, chat_id:, username: nil)
      return [ :invalid, nil ] if token.blank? || chat_id.blank?

      transaction do
        link = lock.find_by(link_token_digest: digest(token))
        if link.nil? || !link.link_token_expires_at&.future?
          [ :invalid, nil ]
        elsif where.not(id: link.id).exists?(chat_id:)
          [ :chat_taken, nil ]
        else
          link.update!(chat_id:, telegram_username: username, linked_at: Time.current,
                       link_token_digest: nil, link_token_expires_at: nil)
          [ :linked, link ]
        end
      end
    end
  end

  def linked? = chat_id.present?

  # A fresh one-time token for `/start`; any earlier one stops working.
  def issue_link_token!
    token = SecureRandom.urlsafe_base64(24)
    update!(link_token_digest: self.class.digest(token), link_token_expires_at: TOKEN_TTL.from_now)
    token
  end

  def unlink!
    update!(chat_id: nil, telegram_username: nil, linked_at: nil, assistant_chat: nil,
            link_token_digest: nil, link_token_expires_at: nil)
  end

  def locale
    [ user.locale, family.locale ].compact_blank.map(&:to_sym).find { I18n.available_locales.include?(_1) } || FALLBACK_LOCALE
  end

  def time_zone = ActiveSupport::TimeZone[family.timezone.to_s] || Time.zone

  # Runs the block in the user's language and time zone, as a request of theirs would.
  def as_user(&block)
    I18n.with_locale(locale) { Time.use_zone(time_zone, &block) }
  end

  # The bot is a preview feature, gated per user like any other (PreviewGateable).
  def usable? = user.active? && user.preview_features_enabled?

  # Accounts the bot may write an expense to.
  def writable_accounts = family.accounts.writable_by(user).visible

  # Asks the assistant in today's Telegram chat, starting a new one each day so a long history
  # doesn't ride along with every question. The reply is relayed back (Telegram::RelayReplyJob).
  def ask_assistant!(text)
    chat = assistant_chat
    if chat.nil? || chat.user_id != user_id || chat.created_at < Time.current.beginning_of_day
      chat = user.chats.start!(text, model: nil)
      chat.update!(title: I18n.t("telegram.chat_title", text: text.truncate(60)))
      update!(assistant_chat: chat)
      chat.messages.find_by!(type: "UserMessage")
    else
      UserMessage.create!(chat:, content: text, ai_model: Chat.default_model)
    end
  end

  # Whether this user saved anything by hand today, in their time zone: what the reminder asks for.
  def logged_today?
    family.entries.joins(:account).merge(Account.writable_by(user)).merge(Account.manual)
          .where(entries: { created_at: Time.current.all_day }).exists?
  end

  def reminder_due?(now = Time.current)
    now = now.in_time_zone(time_zone)
    reminder_time.present? && last_reminded_on != now.to_date && now.strftime("%H:%M") >= reminder_time
  end

  private
    def default_account_is_writable
      return if default_account_id.blank?
      return if user && family.accounts.writable_by(user).exists?(id: default_account_id)

      errors.add(:default_account, :invalid)
    end
end
