module ChatsHelper
  def chat_frame
    :sidebar_chat
  end

  def chat_view_path(chat)
    return new_chat_path if params[:chat_view] == "new"
    return chats_path if chat.nil? || params[:chat_view] == "all"

    chat.persisted? ? chat_path(chat) : new_chat_path
  end

  # Ready-made prompts for the composer's ⌘ menu. `send: false` only fills the
  # box, for prompts the user must finish (e.g. the expense details).
  CHAT_QUICK_COMMANDS = [
    { key: "log_expense", icon: "receipt", send: false },
    { key: "month_summary", icon: "calendar-days", send: true },
    { key: "bills_due", icon: "calendar-clock", send: true },
    { key: "can_spend", icon: "wallet", send: true },
    { key: "save_more", icon: "piggy-bank", send: true },
    { key: "plan_status", icon: "target", send: true }
  ].freeze

  def chat_quick_commands
    CHAT_QUICK_COMMANDS
  end

  def chat_mention_accounts
    Account.accessible_by(Current.user).visible.alphabetically.limit(20)
  end

  def chat_mention_categories
    Current.family.categories.alphabetically.limit(30)
  end
end
