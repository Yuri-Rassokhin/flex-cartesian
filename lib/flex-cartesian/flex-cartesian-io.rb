module FlexCartesianIO

# unified wrapper method for output
def output(rows = nil, **opts)
  if rows.nil?
    cartesian_output(**opts)
  else
    table_output(rows, **opts)
  end
end

  # internal method
  def separator(sep, format:)
    case format
    when :csv
      [";", ","].include?(sep) ? sep : ";"
    when :markdown
      "|"
    else
      sep
    end
  end

  # internal method for printing headers
  def output_headers(headers:, format:, widths:, stream:, colorize:, separator:, file:, align: true)
    case format
    when :markdown
      stream.print separator
      cells = headers.map.with_index do |h, i|
        cell = align ? h.ljust(widths[i]) : h
        fmt_cell(cell, file: file, colorize: colorize, header: true)
      end
      stream.puts cells.join(separator) + separator
      stream.puts separator + headers.map.with_index { |h, i| "-" * (align ? widths[i] : [h.size, 3].max) }.join(separator) + separator
    when :csv
      stream.puts headers.map.with_index { |h, i| fmt_cell(h, file: file, colorize: colorize, header: true, width: align ? widths[i] : nil) }.join(separator)
    else
      stream.puts separator + headers.map.with_index { |h, i| fmt_cell(h, file: file, colorize: colorize, header: true, width: align ? widths[i] : nil) }.join(separator) + separator
    end
  end

# internal method for output from space
def cartesian_output(separator: "|", colorize: true, align: true, format: :plain, limit: nil, file: nil)
  out = file ? File.open(file, "w") : STDOUT
  begin
    sep = separator(separator, format: format)

    visible_func_names = @derived.keys - (@function_hidden || Set.new).to_a
    headers = @names.map(&:to_s) + visible_func_names.map(&:to_s)

    widths = headers.map do |h|
      base_w = @dimension_widths[h.to_sym].nil? ? @default_width : @dimension_widths[h.to_sym]
      [base_w, h.size].max
    end

    csv_align = format == :csv ? false : align
    output_headers(file: file, headers: headers, format: format, widths: widths, stream: out, colorize: colorize, separator: sep, align: csv_align)

    printed = 0
    cartesian do |vector|
      break if limit && printed >= limit

      v_hash = vector_to_hash!(vector)
      values = vector.members.map { |m| vector.send(m) } + visible_func_names.map { |f| @function_results&.dig(v_hash, f) }
      line = headers.zip(values).map.with_index { |(_dim, val), i| fmt_cell(val, file: file, colorize: colorize, width: csv_align ? widths[i] : nil) }.join(sep)
      case format
      when :plain, :markdown
        out.puts sep + line + sep
      when :csv
        out.puts line
      else
        out.puts sep + line + sep
      end
      printed += 1
    end
  ensure
    out.close if out.is_a?(File) && !out.closed?
  end
end

def import(path, format: :json)
  data = case format
  when :json
    JSON.parse(File.read(path), symbolize_names: true)
  when :yaml
    YAML.safe_load(File.read(path), permitted_classes: [Symbol], symbolize_names: true)
  else
    raise ArgumentError, "Unsupported format: #{format}. Only :json and :yaml are supported."
  end

  raise TypeError, "Expected parsed data to be a Hash" unless data.is_a?(Hash)

  @dimensions = data
  update_space_structures if respond_to?(:update_space_structures, true) && @logger
  self
end

def export(path, format: :json)
  case format
  when :json
    File.write(path, JSON.pretty_generate(@dimensions))
  when :yaml
    File.write(path, YAML.dump(@dimensions))
  else
    raise ArgumentError, "Unsupported format: #{format}. Only :json and :yaml are supported."
  end
end

  def from_json(path)
    import(path, format: :json)
  end

  def from_yaml(path)
    import(path, format: :yaml)
  end

  # internal method
  def fmt_cell(value, file:, colorize: false, header: false, width: nil)
    str = case value
          when String then value
          else value.inspect
          end
    str = str.ljust(width) if width

    return str if file

    if !colorize
      str
    elsif header
      str.colorize(:yellow)
    else
      str.colorize(:cyan)
    end
  end

def table_output(rows, separator: "|", colorize: true, align: true, format: :plain, limit: nil, file: nil)
  return if rows.nil? || rows.empty?

  selected_rows = limit ? rows.first(limit) : rows
  return if selected_rows.empty?

  out = file ? File.open(file, "w") : STDOUT
  begin
    sep = separator(separator, format: format)
    headers = selected_rows.first.keys.map(&:to_s)

    widths = headers.to_h do |h|
      values = selected_rows.map { |row| fmt_cell(row[h.to_sym], file: true).size }
      [h, [h.size, *values].max]
    end

    csv_align = format == :csv ? false : align
    output_headers(file: file, headers: headers, format: format, widths: widths.values, stream: out, colorize: colorize, separator: sep, align: csv_align)

    selected_rows.each do |row|
      line = headers.map { |h| fmt_cell(row[h.to_sym], file: file, colorize: colorize, width: csv_align ? widths[h] : nil) }.join(sep)
      case format
      when :plain, :markdown
        out.puts sep + line + sep
      when :csv
        out.puts line
      else
        out.puts sep + line + sep
      end
    end
  ensure
    out.close if out.is_a?(File) && !out.closed?
  end
end

end

module FlexOutput
  def cartesian_output(separator: "|", colorize: true)
    return puts "(empty struct)" unless respond_to?(:members) && respond_to?(:values)

    values_list = members.zip(values.map { |v| v.inspect })

    widths = values_list.map { |k, v| [k.to_s.size, v.size].max }

    line = values_list.each_with_index.map do |(_, val), i|
      str = val.to_s
      str = str.ljust(widths[i])
      colorize ? str.colorize(:cyan) : str
    end

    puts line.join(separator)
  end
end
