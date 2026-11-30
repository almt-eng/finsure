class Folego::InterpretSpreadsheetJob < ApplicationJob
  queue_as :ai_low_priority

  def perform(import)
    return if import.finished? || import.review?

    import.update!(status: "processing", error: nil)
    grid = import.grid.presence || import.file.open { |file| Folego::SpreadsheetReader.call(file, filename: import.filename) }
    proposal = Folego::SpreadsheetInterpreter.new(family: import.family, grid: grid).call
    import.update!(grid: grid, proposal: proposal, status: "review")
  rescue Folego::SpreadsheetReader::Error, Folego::SpreadsheetInterpreter::Error => e
    import.fail!(e.message)
  rescue StandardError => e
    Rails.logger.error("[Folego] spreadsheet import #{import.id} failed: #{e.class}: #{e.message}")
    import.fail!("Algo deu errado ao ler a planilha. Tente de novo.")
  end
end
