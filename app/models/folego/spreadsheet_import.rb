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

  # Still being read or waiting for review, recent enough that the person may come back to it.
  scope :resumable, -> { where(status: %w[uploaded processing review], created_at: 7.days.ago..) }

  STATUSES.each do |name|
    define_method("#{name}?") { status == name }
  end

  def self.latest_resumable = resumable.order(created_at: :desc).first

  def items
    Array(proposal["items"])
  end

  def questions
    items.select { |item| item["question"].present? }
  end

  # While the AI reads: when it started and the part it is on ({ "part", "parts", "first_row",
  # "last_row", "started_at" }); empty before the job starts and once the proposal is in.
  def progress
    processing? ? proposal.fetch("progress", {}) : {}
  end

  def start_reading!
    update!(status: "processing", error: nil, proposal: { "progress" => { "started_at" => Time.current.iso8601 } })
  end

  # Folego::SpreadsheetInterpreter::Part the AI is about to read.
  def reading_part!(part)
    current = progress.merge("part" => part.number, "parts" => part.total, "first_row" => part.first_row, "last_row" => part.last_row)
    update_columns(proposal: { "progress" => current }, updated_at: Time.current)
  end

  def filled_row_count
    grid.count { |row| Array(row).any? { |cell| cell.to_s.strip.present? } }
  end

  # No news from the job for a while: the worker may have restarted mid-read.
  def stalled?
    (uploaded? && created_at < 2.minutes.ago) || (processing? && updated_at < 4.minutes.ago)
  end

  def started_at
    Time.zone.parse(progress["started_at"].to_s) if progress["started_at"]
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
