# Which account an expense from the bot goes to: one the message names ("uber 23 nubank"), else
# the account chosen on the Telegram settings page, else the user's default account, else the one
# the bot last wrote to, else the first manual everyday account. Only accounts the user can write
# to are ever considered.
class Telegram::AccountPicker
  EVERYDAY = %w[Depository CreditCard].freeze

  Pick = Data.define(:account, :hint_words)

  def initialize(link)
    @link = link
  end

  def pick(text)
    accounts = @link.writable_accounts.to_a
    return Pick.new(account: nil, hint_words: []) if accounts.empty?

    named, words = named_in(text, accounts)
    account = named || preferred(accounts) || last_used(accounts) || first_everyday(accounts) || accounts.first
    Pick.new(account:, hint_words: words || [])
  end

  private
    def named_in(text, accounts)
      words = normalize(text).split
      accounts.each do |account|
        name_words = normalize(account.name).split.select { _1.length >= 3 }
        found = name_words & words
        return [ account, found ] if found.any?
      end
      nil
    end

    def preferred(accounts)
      [ @link.default_account_id, @link.user.default_account_id ].compact.lazy.filter_map { |id| accounts.find { _1.id == id } }.first
    end

    def last_used(accounts)
      id = Entry.where(account_id: accounts.map(&:id), source: "telegram").order(created_at: :desc).pick(:account_id)
      accounts.find { _1.id == id }
    end

    def first_everyday(accounts)
      manual_ids = Account.manual.where(id: accounts.map(&:id)).pluck(:id)
      everyday = accounts.select { EVERYDAY.include?(_1.accountable_type) }
      everyday.find { manual_ids.include?(_1.id) } || everyday.first
    end

    def normalize(text) = I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9 ]/, " ")
end
