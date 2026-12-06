require "test_helper"

class Telegram::CallbackDataTest < ActiveSupport::TestCase
  test "round-trips ids within Telegram's 64 bytes" do
    transaction_id, category_id = SecureRandom.uuid, SecureRandom.uuid
    data = Telegram::CallbackData.build("set", transaction_id, category_id)

    assert_operator data.bytesize, :<=, 64
    assert_equal [ "set", transaction_id, category_id ], Telegram::CallbackData.parse(data).to_h.values
  end

  test "rejects anything else" do
    assert_nil Telegram::CallbackData.parse("drop:tables")
    assert_nil Telegram::CallbackData.parse("undo:short")
    assert_nil Telegram::CallbackData.parse("set:#{Telegram::CallbackData.pack(SecureRandom.uuid)}")
  end
end
