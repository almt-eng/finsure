class Folego::InterpretSpreadsheetJob < ApplicationJob
  # User-started prompt work, like statement extraction.
  queue_as { Ai::Routes::QUEUES.fetch(:prompt) }

  def perform(import)
    return if import.finished? || import.review?

    import.start_reading!
    grid = import.grid.presence || import.file.open { |file| Folego::SpreadsheetReader.call(file, filename: import.filename) }
    proposal = Folego::SpreadsheetInterpreter.new(family: import.family, user: import.user, grid: grid,
                                                  on_progress: ->(part) { import.reading_part!(part) }).call
    import.update!(grid: grid, proposal: proposal, status: "review")
  rescue Folego::SpreadsheetReader::Error, Folego::SpreadsheetInterpreter::Error => e
    Rails.logger.warn("[Folego] spreadsheet import #{import.id} failed: #{e.message}")
    import.fail!(e.message)
  rescue StandardError => e
    Rails.logger.error("[Folego] spreadsheet import #{import.id} failed: #{e.class}: #{e.message}")
    import.fail!("Algo deu errado ao ler a planilha. Tente de novo.")
  end
end
