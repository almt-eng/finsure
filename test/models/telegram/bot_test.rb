require "test_helper"

class Telegram::BotTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include TelegramTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
  end

  def process(update)
    with_telegram_env { Telegram::Bot.new(update).process }
  end

  test "/start with a valid token links the chat and greets the user" do
    sent = stub_telegram
    @user.update!(locale: "pt-BR", preferences: @user.preferences.merge("preview_features_enabled" => true))
    token = TelegramLink.create!(user: @user).issue_link_token!

    process(telegram_message(text: "/start #{token}"))

    assert_equal 4242, @user.telegram_link.reload.chat_id
    assert_match "Pronto, Bob", sent_texts(sent).sole
  end

  test "/start with a bad token links nothing" do
    sent = stub_telegram

    process(telegram_message(text: "/start bogus"))

    assert_not TelegramLink.exists?(chat_id: 4242)
    assert_match "não vale mais", sent_texts(sent).sole
  end

  test "an unlinked chat is told how to link and nothing is written" do
    sent = stub_telegram

    assert_no_difference -> { Entry.count } do
      process(telegram_message(text: "uber 23"))
    end
    assert_match "não está vinculado", sent_texts(sent).sole
  end

  test "group chats are ignored" do
    sent = stub_telegram
    link_telegram(@user)
    update = telegram_message(text: "uber 23")
    update["message"]["chat"]["type"] = "group"

    assert_no_difference -> { Entry.count } do
      process(update)
    end
    assert_empty sent
  end

  test "users without preview features are told to turn them on" do
    sent = stub_telegram
    link_telegram(@user)
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    assert_no_difference -> { Entry.count } do
      process(telegram_message(text: "uber 23"))
    end
    assert_match "prévia", sent_texts(sent).sole
  end

  test "a typed expense is logged on a writable account with a guessed category, once" do
    sent = stub_telegram
    link_telegram(@user, default_account: accounts(:depository))

    assert_difference -> { Entry.count }, 1 do
      process(telegram_message(text: "gastei 52,90 no restaurante"))
      process(telegram_message(text: "gastei 52,90 no restaurante"))   # Telegram delivered it twice
    end

    entry = Entry.order(:created_at).last
    assert_equal accounts(:depository), entry.account
    assert_equal BigDecimal("52.90"), entry.amount
    assert_equal "Restaurante", entry.name
    assert_equal "telegram", entry.source
    assert_equal categories(:food_and_drink), entry.entryable.category, "a keyword matched to the family's default category name"
    reply = sent.find { _1.first == "sendMessage" }.last
    assert_match "Restaurante", reply["text"]
    assert_equal %w[ok cat undo], reply["reply_markup"]["inline_keyboard"].first.map { _1["callback_data"].split(":").first }
  end

  test "a payee named in an earlier transaction gets that transaction's category" do
    stub_telegram
    link_telegram(@user, default_account: accounts(:depository))
    process(telegram_message(text: "padaria do zé 12", message_id: 1))
    Entry.order(:created_at).last.entryable.update!(category: categories(:food_and_drink))

    process(telegram_message(text: "padaria do zé 9", message_id: 2))

    assert_equal categories(:food_and_drink), Entry.order(:created_at).last.entryable.category
  end

  test "the undo button deletes the expense; the category button sets one" do
    sent = stub_telegram
    link_telegram(@user, default_account: accounts(:depository))
    process(telegram_message(text: "uber 23"))
    transaction = Entry.order(:created_at).last.entryable

    process(telegram_callback(Telegram::CallbackData.build("set", transaction.id, categories(:food_and_drink).id)))
    assert_equal categories(:food_and_drink), transaction.reload.category

    assert_difference -> { Entry.count }, -1 do
      process(telegram_callback(Telegram::CallbackData.build("undo", transaction.id)))
    end
    assert_match "Desfeito", sent_texts(sent, "editMessageText").last
  end

  test "a chat can never touch another family's transactions" do
    sent = stub_telegram
    other = users(:empty)
    link_telegram(other)
    transaction = @family.transactions.first
    entry_count = Entry.count

    process(telegram_callback(Telegram::CallbackData.build("undo", transaction.id)))
    process(telegram_callback(Telegram::CallbackData.build("set", transaction.id, categories(:food_and_drink).id)))

    assert_equal entry_count, Entry.count
    assert Transaction.exists?(transaction.id)
    assert_not_equal categories(:food_and_drink), transaction.reload.category
    assert sent.select { _1.first == "answerCallbackQuery" }.all? { _1.last["text"].include?("não existe") }
  end

  test "another family's category can't be set on your transaction" do
    stub_telegram
    link_telegram(@user, default_account: accounts(:depository))
    process(telegram_message(text: "uber 23"))
    transaction = Entry.order(:created_at).last.entryable
    foreign = Category.create!(name: "Foreign", family: families(:empty))

    process(telegram_callback(Telegram::CallbackData.build("set", transaction.id, foreign.id)))

    assert_not_equal foreign, transaction.reload.category
  end

  test "an expense on another family's account can't be forced through the account hint" do
    stub_telegram
    other = users(:empty)
    link_telegram(other)

    assert_no_difference -> { accounts(:depository).entries.count } do
      process(telegram_message(text: "uber 23 checking"))
    end
  end

  test "a question is asked of the assistant in the user's Telegram chat" do
    sent = stub_telegram
    link = link_telegram(@user)

    assert_difference -> { @user.chats.count }, 1 do
      assert_enqueued_with(job: AssistantResponseJob) do
        process(telegram_message(text: "quanto ainda posso gastar este mês?"))
      end
    end
    assert_equal "quanto ainda posso gastar este mês?", link.reload.assistant_chat.messages.find_by(type: "UserMessage").content
    assert_equal [ "sendChatAction" ], sent.map(&:first)

    assert_no_difference -> { @user.chats.count } do
      process(telegram_message(text: "e na semana que vem?"))
    end
  end

  test "a question without the AI switch on is answered with how to turn it on" do
    sent = stub_telegram
    link_telegram(@user)
    @user.update!(ai_enabled: false)

    assert_no_difference -> { Chat.count } do
      process(telegram_message(text: "quanto gastei?"))
    end
    assert_match "assistente", sent_texts(sent).sole
  end

  test "a photo is read in a job" do
    sent = stub_telegram
    link = link_telegram(@user)

    assert_enqueued_with(job: Telegram::ReceiptJob, args: [ link, "big", "image/jpeg", 10 ]) do
      process(telegram_message(photo: [ { file_id: "small", file_size: 10 }, { file_id: "big", file_size: 900 } ]))
    end
    assert_match "Lendo", sent_texts(sent).sole
  end

  test "/hoje and /mes summarize spending; /lembrete sets the reminder" do
    sent = stub_telegram
    link = link_telegram(@user, default_account: accounts(:depository))
    process(telegram_message(text: "mercado 52,90", message_id: 1))

    process(telegram_message(text: "/hoje"))
    process(telegram_message(text: "/mes"))
    process(telegram_message(text: "/lembrete 21h"))

    today, month, reminder = sent_texts(sent).last(3)
    assert_match "Mercado", today
    assert_match "Gasto:", month
    assert_match "21:00", reminder
    assert_equal "21:00", link.reload.reminder_time
  end
end
