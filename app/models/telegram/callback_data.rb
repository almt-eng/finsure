# Inline-button payloads. Telegram allows 64 bytes, so UUIDs travel as 22-character base64url.
#
#   ok:<txn>          keep the expense, drop the buttons
#   undo:<txn>        delete it
#   cat:<txn>         show the category list
#   set:<txn>:<cat>   set that category
#   back:<txn>        back to the main buttons
module Telegram::CallbackData
  ACTIONS = %w[ok undo cat set back].freeze
  UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

  Parsed = Data.define(:action, :transaction_id, :category_id)

  module_function

  def build(action, transaction_id, category_id = nil)
    [ action, pack(transaction_id), (pack(category_id) if category_id) ].compact.join(":")
  end

  def parse(data)
    action, transaction, category = data.to_s.split(":", 3)
    return unless ACTIONS.include?(action)

    transaction_id = unpack(transaction)
    return unless transaction_id

    category_id = unpack(category) if action == "set"
    return if action == "set" && category_id.nil?

    Parsed.new(action:, transaction_id:, category_id:)
  end

  def pack(uuid)
    raise ArgumentError, "not a UUID" unless uuid.to_s.match?(UUID)

    Base64.urlsafe_encode64([ uuid.delete("-") ].pack("H*"), padding: false)
  end

  def unpack(packed)
    return if packed.blank? || packed.length != 22

    hex = Base64.urlsafe_decode64(packed).unpack1("H*")
    return unless hex.length == 32

    [ hex[0, 8], hex[8, 4], hex[12, 4], hex[16, 4], hex[20, 12] ].join("-")
  rescue ArgumentError
    nil
  end
end
