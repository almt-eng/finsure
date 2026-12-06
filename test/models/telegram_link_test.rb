require "test_helper"

class TelegramLinkTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @link = TelegramLink.create!(user: @user)
  end

  test "a token links the chat that sends it, once" do
    token = @link.issue_link_token!

    status, link = TelegramLink.claim(token, chat_id: 4242, username: "bob")

    assert_equal :linked, status
    assert_equal 4242, link.reload.chat_id
    assert_equal "bob", link.telegram_username
    assert_nil link.link_token_digest
    assert_equal [ :invalid, nil ], TelegramLink.claim(token, chat_id: 5555)
  end

  test "only a digest of the token is stored" do
    token = @link.issue_link_token!

    assert_not_equal token, @link.reload.link_token_digest
    assert_equal TelegramLink.digest(token), @link.link_token_digest
  end

  test "an expired or unknown token links nothing" do
    token = @link.issue_link_token!

    travel TelegramLink::TOKEN_TTL + 1.minute do
      assert_equal [ :invalid, nil ], TelegramLink.claim(token, chat_id: 4242)
    end
    assert_equal [ :invalid, nil ], TelegramLink.claim("nope", chat_id: 4242)
    assert_nil @link.reload.chat_id
  end

  test "a chat linked to one user can't be claimed by another" do
    TelegramLink.create!(user: users(:family_member), chat_id: 4242, linked_at: Time.current)
    token = @link.issue_link_token!

    assert_equal [ :chat_taken, nil ], TelegramLink.claim(token, chat_id: 4242)
    assert_nil @link.reload.chat_id
  end

  test "a user has one link" do
    assert_not TelegramLink.new(user: @user).valid?
  end

  test "the default account must be one the user can write to" do
    @link.default_account = accounts(:depository)
    assert @link.valid?

    @link.default_account = Account.create!(family: families(:empty), name: "Other family", balance: 0, currency: "USD",
                                            accountable: Depository.new)
    assert_not @link.valid?
  end

  test "the reminder is due once a day, after its time, in the family's time zone" do
    @user.family.update!(timezone: "America/Sao_Paulo")
    @link.update!(reminder_time: "21:00")
    zone = ActiveSupport::TimeZone["America/Sao_Paulo"]

    assert_not @link.reminder_due?(zone.local(2026, 12, 6, 20, 59))
    assert @link.reminder_due?(zone.local(2026, 12, 6, 21, 0))
    @link.update!(last_reminded_on: Date.new(2026, 12, 6))
    assert_not @link.reminder_due?(zone.local(2026, 12, 6, 22, 0))
    assert @link.reminder_due?(zone.local(2026, 12, 7, 21, 30))
  end

  test "rejects reminder times off the half hour" do
    assert_not @link.update(reminder_time: "21:15")
    assert @link.update(reminder_time: "")
    assert_nil @link.reminder_time
  end

  test "speaks the user's language, Portuguese when none is set" do
    @user.update!(locale: "en")
    assert_equal :en, @link.locale

    @user.update!(locale: nil)
    @user.family.update!(locale: "pt-BR")
    assert_equal :"pt-BR", @link.reload.locale
  end
end
