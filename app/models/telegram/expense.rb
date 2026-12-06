# Writes an expense (or income) from the bot through the assistant's own transaction tools, which
# use the app's Entry + Transaction path and check the user's account access, and answers the
# inline buttons on the confirmation: keep, change category, undo.
class Telegram::Expense
  include ERB::Util

  CATEGORY_BUTTONS = 12

  Logged = Data.define(:transaction, :text, :reply_markup)

  def initialize(link)
    @link = link
  end

  # Returns Logged, or a Symbol saying why nothing was written (:no_account, :failed).
  # `source_id` makes the write idempotent, so a retried job doesn't log the expense twice.
  def log(amount:, name:, date:, kind:, source_id:, text: name, category_name: nil)
    pick = Telegram::AccountPicker.new(link).pick(text)
    return :no_account unless pick.account

    name = strip_words(name, pick.hint_words).presence || I18n.t("telegram.expense.default_name.#{kind}")
    guesser = Telegram::CategoryGuesser.new(family)
    category = guesser.find_by_name(category_name) || guesser.guess(name)

    result = Assistant::Function::CreateTransaction.new(user).call({
      "account_id" => pick.account.id, "date" => date.iso8601, "amount" => amount.to_s, "type" => kind.to_s,
      "name" => name.truncate(120), "category_id" => category&.id, "external_id" => source_id.to_s, "source" => "telegram"
    }.compact)
    return log_failure(result) unless result[:success]

    transaction = Transaction.find(result.dig(:transaction, :id))
    Logged.new(transaction:, text: summary(transaction), reply_markup: main_keyboard(transaction))
  end

  # A writable transaction of this user's, or nil: the buttons never reach anyone else's.
  def find_transaction(id)
    Transaction.joins(entry: :account).merge(family.accounts.writable_by(user)).find_by(id:)
  end

  def summary(transaction, status: :logged)
    entry = transaction.entry
    details = [
      "🏷️ #{h(transaction.category&.name || I18n.t("telegram.expense.no_category"))}",
      "💳 #{h(entry.account.name)}",
      "📅 #{entry.date.strftime(family.date_format)}"
    ].join(" · ")
    "#{I18n.t("telegram.expense.#{status}")} <b>#{h(entry.name)}</b> · #{h(money(entry))}\n#{details}"
  end

  def main_keyboard(transaction)
    { inline_keyboard: [ [
      button("telegram.buttons.confirm", Telegram::CallbackData.build("ok", transaction.id)),
      button("telegram.buttons.category", Telegram::CallbackData.build("cat", transaction.id)),
      button("telegram.buttons.undo", Telegram::CallbackData.build("undo", transaction.id))
    ] ] }
  end

  def category_keyboard(transaction)
    rows = frequent_categories.map { |category| { text: category.name.truncate(30), callback_data: Telegram::CallbackData.build("set", transaction.id, category.id) } }
                              .each_slice(2).to_a
    { inline_keyboard: rows + [ [ button("telegram.buttons.back", Telegram::CallbackData.build("back", transaction.id)) ] ] }
  end

  def set_category(transaction, category_id)
    result = Assistant::Function::UpdateTransaction.new(user).call({ "id" => transaction.id, "category_id" => category_id })
    result[:success] != false
  end

  # Returns the deleted transaction's summary line, or nil when it couldn't be deleted.
  def undo(transaction)
    text = summary(transaction, status: :undone)
    result = Assistant::Function::DeleteTransaction.new(user).call({ "id" => transaction.id })
    result[:success] ? text : nil
  end

  private
    attr_reader :link

    delegate :user, :family, to: :link

    def button(key, data) = { text: I18n.t(key), callback_data: data }

    def money(entry) = Money.new(entry.amount.abs, entry.currency).format

    # The family's categories, the ones used most in the last 90 days first.
    def frequent_categories
      used = family.transactions.joins(:entry).where(entries: { date: 90.days.ago.to_date.. }).where.not(category_id: nil)
                   .group(:category_id).order(Arel.sql("COUNT(*) DESC")).limit(CATEGORY_BUTTONS).pluck(:category_id)
      categories = family.categories.where(id: used).index_by(&:id)
      picked = used.filter_map { categories[_1] }
      picked + family.categories.where.not(id: picked.map(&:id)).alphabetically.limit(CATEGORY_BUTTONS - picked.size).to_a
    end

    def strip_words(name, words)
      return name if words.empty?

      name.split.reject { I18n.transliterate(_1).downcase.in?(words) }.join(" ")
    end

    def log_failure(result)
      DebugLogEntry.capture(category: "telegram", level: "warn", message: "Telegram expense not saved",
                            source: self.class.name, family:, user:, metadata: { error: result[:error], message: result[:message] })
      :failed
    end
end
