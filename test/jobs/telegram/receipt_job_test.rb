require "test_helper"

class Telegram::ReceiptJobTest < ActiveJob::TestCase
  include TelegramTestHelper

  setup do
    @user = users(:family_admin)
    @link = link_telegram(@user, default_account: accounts(:depository))
    use_ai_routes(extract_pdf: %w[openai/gpt-4.1-mini])
    stub_request(:get, %r{\Ahttps://api\.telegram\.org/file/bot}).to_return(status: 200, body: "JPEGBYTES")
    DocumentFile::ImageCleaner.stubs(:call).returns("CLEANJPEG")
  end

  def stub_get_file(sent)
    stub_request(:post, %r{/getFile\z}).to_return(status: 200, body: { ok: true, result: { file_path: "photos/1.jpg", file_size: 9 } }.to_json)
    sent
  end

  test "reads the receipt with the vision model and logs it like a typed expense" do
    sent = stub_get_file(stub_telegram)
    requests = stub_ai(:extract_pdf, returns: { merchant: "Drogasil", total: 18.5, date: Date.current.iso8601, currency: "BRL",
                                                category_name: "Food & Drink" })

    assert_difference -> { Entry.count }, 1 do
      with_telegram_env { Telegram::ReceiptJob.perform_now(@link, "file-1", "image/jpeg", 10) }
    end

    entry = Entry.order(:created_at).last
    assert_equal "Drogasil", entry.name
    assert_equal BigDecimal("18.5"), entry.amount
    assert_equal categories(:food_and_drink), entry.entryable.category
    assert_equal [ "CLEANJPEG" ], requests.sole.attachments.map(&:data)
    assert_equal "receipt.jpg", requests.sole.attachments.sole.filename
    assert_match "Drogasil", sent_texts(sent).sole
  end

  test "an unreadable receipt logs nothing and says so" do
    sent = stub_get_file(stub_telegram)
    stub_ai(:extract_pdf, returns: { merchant: nil, total: nil, date: nil, currency: nil, category_name: nil })

    assert_no_difference -> { Entry.count } do
      with_telegram_env { Telegram::ReceiptJob.perform_now(@link, "file-1", "image/jpeg", 10) }
    end
    assert_match "Não consegui ler", sent_texts(sent).sole
  end

  test "runs on extract_pdf's AI queue" do
    assert_equal Ai::Routes.queue_for(:extract_pdf), Telegram::ReceiptJob.new.queue_name
  end
end
