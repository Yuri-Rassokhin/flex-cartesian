# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'
require 'stringio'
require 'json'
require 'yaml'
require 'csv'

require 'flex-cartesian'

module FlexCartesian211TestHelper
  def capture_stdout
    old_stdout = $stdout
    buffer = StringIO.new
    $stdout = buffer
    yield
    buffer.string
  ensure
    $stdout = old_stdout
  end

  # Перехватывает прямую запись в дескриптор STDOUT (используется в FlexCartesianIO и ProgressBar)
  def capture_fd_stdout
    read_io, write_io = IO.pipe
    saved_stdout = STDOUT.dup
    old_rb_stdout = $stdout
    STDOUT.reopen(write_io)
    $stdout = STDOUT
    begin
      yield
    ensure
      begin
        STDOUT.flush
      rescue StandardError
        nil
      end
      STDOUT.reopen(saved_stdout)
      $stdout = old_rb_stdout
      saved_stdout.close
      write_io.close
    end
    read_io.read
  ensure
    read_io&.close unless read_io&.closed?
  end

  # Создает минимальный валидный .xlsx (включая xl/styles.xml для Roo::Excelx) без бинарных фикстур
  def create_minimal_xlsx(path, headers, rows)
    require 'zip'

    col_letter = ->(idx) { ('A'.ord + idx).chr }
    xml_escape = ->(s) { s.to_s.gsub('&', '&amp;').gsub('<', '&lt;').gsub('>', '&gt;').gsub('"', '&quot;') }

    all_rows = [headers] + rows
    sheet_rows_xml = all_rows.each_with_index.map do |r, r_idx|
      row_num = r_idx + 1
      cells_xml = r.each_with_index.map do |val, c_idx|
        ref = "#{col_letter.call(c_idx)}#{row_num}"
        if val.is_a?(Numeric) && r_idx > 0
          %(<c r="#{ref}"><v>#{val}</v></c>)
        else
          %(<c r="#{ref}" t="inlineStr"><is><t>#{xml_escape.call(val)}</t></is></c>)
        end
      end.join
      %(<row r="#{row_num}">#{cells_xml}</row>)
    end.join

    content_types = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
        <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
        <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
      </Types>
    XML

    root_rels = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
      </Relationships>
    XML

    workbook = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
                xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <sheets>
          <sheet name="Sheet1" sheetId="1" r:id="rId1"/>
        </sheets>
      </workbook>
    XML

    workbook_rels = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
      </Relationships>
    XML

    styles = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>
        <fills count="1"><fill><patternFill patternType="none"/></fill></fills>
        <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
        <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
        <cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>
      </styleSheet>
    XML

    sheet1 = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetData>#{sheet_rows_xml}</sheetData>
      </worksheet>
    XML

    FileUtils.rm_f(path)
    write_entries = lambda do |zipfile|
      zipfile.get_output_stream('[Content_Types].xml') { |f| f.write(content_types) }
      zipfile.get_output_stream('_rels/.rels') { |f| f.write(root_rels) }
      zipfile.get_output_stream('xl/workbook.xml') { |f| f.write(workbook) }
      zipfile.get_output_stream('xl/_rels/workbook.xml.rels') { |f| f.write(workbook_rels) }
      zipfile.get_output_stream('xl/styles.xml') { |f| f.write(styles) }
      zipfile.get_output_stream('xl/worksheets/sheet1.xml') { |f| f.write(sheet1) }
    end

    if Zip::File.method(:open).parameters.any? { |type, name| name == :create && %i[key keyreq].include?(type) }
      Zip::File.open(path, create: true, &write_entries)
    else
      Zip::File.open(path, Zip::File::CREATE, &write_entries)
    end
    path
  end
end
