require "test_helper"

class Folego::SpreadsheetReaderTest < ActiveSupport::TestCase
  test "reads an xlsx with shared strings, numbers and formulas" do
    rows = Folego::SpreadsheetReader.call(StringIO.new(build_xlsx), filename: "Finanças.xlsx")

    assert_equal [ "Categoria", "Descrição", "Mês 11", "Mês 12" ], rows.first
    assert_equal [ "Empréstimos", "Acordo Sicoob 14x", "1000", "1000" ], rows.second
    assert_equal [ "RESUMO", "TOTAL", "1000", "1000" ], rows.third
  end

  test "reads a semicolon csv and drops empty rows" do
    csv = "Descrição;Nov;Dez\n;;\nUnimed;1677;1677\n"
    rows = Folego::SpreadsheetReader.call(StringIO.new(csv), filename: "plano.csv")

    assert_equal [ [ "Descrição", "Nov", "Dez" ], [ "Unimed", "1677", "1677" ] ], rows
  end

  test "an unreadable xlsx raises a friendly error" do
    assert_raises(Folego::SpreadsheetReader::Error) do
      Folego::SpreadsheetReader.call(StringIO.new("not a zip"), filename: "x.xlsx")
    end
  end

  private
    def build_xlsx
      strings = [ "Categoria", "Descrição", "Mês 11", "Mês 12", "Empréstimos", "Acordo Sicoob 14x", "RESUMO", "TOTAL" ]
      sst = %(<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">#{strings.map { |s| "<si><t>#{s}</t></si>" }.join}</sst>)
      sheet = <<~XML
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>
        <row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c><c r="D1" t="s"><v>3</v></c></row>
        <row r="2"><c r="A2" t="s"><v>4</v></c><c r="B2" t="s"><v>5</v></c><c r="C2"><v>1000</v></c><c r="D2"><v>1000</v></c></row>
        <row r="4"><c r="A4" t="s"><v>6</v></c><c r="B4" t="s"><v>7</v></c><c r="C4"><f>SUM(C2:C2)</f><v>1000</v></c><c r="D4"><f>SUM(D2:D2)</f><v>1000</v></c></row>
        </sheetData></worksheet>
      XML
      workbook = %(<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Página1" sheetId="1" r:id="rId1"/></sheets></workbook>)
      rels = %(<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/></Relationships>)

      buffer = Zip::OutputStream.write_buffer do |zip|
        { "xl/workbook.xml" => workbook, "xl/_rels/workbook.xml.rels" => rels, "xl/sharedStrings.xml" => sst, "xl/worksheets/sheet1.xml" => sheet }.each do |name, body|
          zip.put_next_entry(name)
          zip.write(body)
        end
      end
      buffer.string
    end
end
