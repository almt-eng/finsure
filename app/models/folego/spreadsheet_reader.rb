# Reads a user's planning spreadsheet (.xlsx or .csv) into a plain grid of
# strings, the shape the AI interpreter receives. XLSX is read straight from
# its XML parts (rubyzip + Nokogiri): the first worksheet with data, shared
# strings resolved, formula cells read as their cached value.
class Folego::SpreadsheetReader
  class Error < StandardError; end

  MAX_ROWS = 300
  MAX_COLS = 40
  MAX_UNCOMPRESSED = 10.megabytes
  NS = { "m" => "http://schemas.openxmlformats.org/spreadsheetml/2006/main" }.freeze

  def self.call(io, filename:)
    new(io, filename: filename).call
  end

  def initialize(io, filename:)
    @io = io
    @filename = filename.to_s
  end

  def call
    rows = File.extname(@filename).downcase == ".csv" ? read_csv : read_xlsx
    rows = rows.first(MAX_ROWS).map { |row| row.first(MAX_COLS).map { |cell| clean(cell) } }
    rows = rows.reject { |row| row.all?(&:nil?) }
    raise Error, "A planilha está vazia." if rows.empty?

    width = rows.map { |row| row.rindex { |cell| !cell.nil? }.to_i + 1 }.max
    rows.map { |row| row.first(width).fill(nil, row.size...width) }
  end

  private
    def clean(value)
      text = value.to_s.strip
      text.empty? ? nil : text
    end

    def read_csv
      content = @io.read.to_s.force_encoding("UTF-8")
      content = content.encode("UTF-8", "ISO-8859-1") unless content.valid_encoding?
      content = content.delete_prefix("﻿")
      separator = content.lines.first.to_s.count(";") > content.lines.first.to_s.count(",") ? ";" : ","
      CSV.parse(content, col_sep: separator, liberal_parsing: true)
    rescue CSV::MalformedCSVError => e
      raise Error, "Não consegui ler o CSV: #{e.message}"
    end

    def read_xlsx
      entries = {}
      Zip::File.open_buffer(@io) do |zip|
        zip.each do |entry|
          next unless entry.name.start_with?("xl/") && entry.name.end_with?(".xml", ".rels")
          raise Error, "Arquivo grande demais." if entry.size.to_i > MAX_UNCOMPRESSED

          entries[entry.name] = entry.get_input_stream.read
        end
      end

      strings = shared_strings(entries["xl/sharedStrings.xml"])
      sheet_paths(entries).each do |path|
        rows = sheet_rows(entries[path], strings)
        return rows if rows.any? { |row| row.any?(&:present?) }
      end
      []
    rescue Zip::Error, Nokogiri::XML::SyntaxError
      raise Error, "Não consegui abrir o arquivo .xlsx."
    end

    def shared_strings(xml)
      return [] if xml.blank?

      Nokogiri::XML(xml).xpath("//m:si", NS).map { |si| si.xpath(".//m:t", NS).map(&:text).join }
    end

    def sheet_paths(entries)
      workbook = entries["xl/workbook.xml"]
      rels = entries["xl/_rels/workbook.xml.rels"]
      return entries.keys.grep(%r{\Axl/worksheets/sheet\d+\.xml\z}).sort if workbook.blank? || rels.blank?

      targets = Nokogiri::XML(rels).remove_namespaces!.xpath("//Relationship").to_h { |r| [ r["Id"], r["Target"] ] }
      Nokogiri::XML(workbook).remove_namespaces!.xpath("//sheets/sheet").filter_map do |sheet|
        target = targets[sheet["id"]]
        next unless target

        target = target.delete_prefix("/")
        target.start_with?("xl/") ? target : "xl/#{target}"
      end.select { |path| entries.key?(path) }
    end

    def sheet_rows(xml, strings)
      return [] if xml.blank?

      rows = []
      Nokogiri::XML(xml).xpath("//m:sheetData/m:row", NS).each do |row|
        index = row["r"].to_i - 1
        break if index >= MAX_ROWS
        next if index.negative?

        cells = []
        row.xpath("m:c", NS).each do |cell|
          col = column_index(cell["r"])
          next if col.nil? || col >= MAX_COLS

          cells[col] = cell_value(cell, strings)
        end
        rows[index] = cells
      end
      rows.map { |cells| Array(cells) }
    end

    def cell_value(cell, strings)
      value = cell.at_xpath("m:v", NS)&.text
      case cell["t"]
      when "s" then strings[value.to_i]
      when "inlineStr" then cell.xpath(".//m:t", NS).map(&:text).join
      else value
      end
    end

    def column_index(ref)
      letters = ref.to_s[/\A[A-Z]+/]
      return nil if letters.nil?

      letters.chars.reduce(0) { |sum, char| sum * 26 + (char.ord - 64) } - 1
    end
end
