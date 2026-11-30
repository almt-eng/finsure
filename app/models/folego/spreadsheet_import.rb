# One upload of the user's own planning spreadsheet. The file is read into a
# grid, the AI turns the grid into a proposal of items, the user reviews the
# proposal, and only then is anything written (Folego::ProposalApplier).
class Folego::SpreadsheetImport < ApplicationRecord
  STATUSES = %w[uploaded processing review applied failed].freeze
  MAX_FILE_SIZE = 2.megabytes
  ALLOWED_EXTENSIONS = %w[.xlsx .csv].freeze

  belongs_to :family
  belongs_to :user, optional: true
  has_one_attached :file

  validates :status, inclusion: { in: STATUSES }
  validate :file_acceptable, on: :create

  STATUSES.each do |name|
    define_method("#{name}?") { status == name }
  end

  def items
    Array(proposal["items"])
  end

  def questions
    items.select { |item| item["question"].present? }
  end

  def finished?
    applied? || failed?
  end

  def fail!(message)
    update!(status: "failed", error: message.to_s.truncate(500))
  end

  private
    def file_acceptable
      unless file.attached?
        errors.add(:file, :blank)
        return
      end

      ext = File.extname(file.filename.to_s).downcase
      errors.add(:file, :invalid) unless ALLOWED_EXTENSIONS.include?(ext)
      errors.add(:file, :too_large) if file.blob.byte_size > MAX_FILE_SIZE
    end
end
