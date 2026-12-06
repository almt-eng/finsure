# What a receipt photo (or PDF) sent to the Telegram bot says: the merchant, the total, the date
# and a category from the family's list. It reads an upload the user sent, as PDF import does,
# so it runs as `extract_pdf`: the same routes (vision-capable models only), consent and data
# manifest ("the document you upload").
class Ai::Generations::ReadReceipt < Ai::Generation
  feature :extract_pdf
  prompt "read_receipt"
  schema_name "receipt"

  def initialize(attachment:, categories:, today:, family:, user: nil)
    super(family:, user:)
    @attachment, @categories, @today = attachment, categories, today
  end

  def schema
    {
      type: "object",
      properties: {
        merchant: { type: %w[string null] },
        total: { type: %w[number null] },
        date: { type: %w[string null] },
        currency: { type: %w[string null] },
        category_name: { type: %w[string null], enum: @categories + [ nil ] }
      },
      required: %w[merchant total date currency category_name],
      additionalProperties: false
    }
  end

  def attachments = [ @attachment ]

  def needs = [ @attachment.capability ]

  def prompt_locals = { categories: @categories, today: @today.iso8601 }
end
