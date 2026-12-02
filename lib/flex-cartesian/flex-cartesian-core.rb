module FlexCartesianCore

attr_reader :function_results, :derived, :names, :dimensiality, :dimensions, :struct, :levels, :raw_size, :index_show, :log
alias_method :dimensionality, :dimensiality

def values
  @levels
end

def index_show
  @index
end

def initialize(dims = nil, path: nil, format: :json, logger: nil, log_level: Logger::WARN, source: nil, uri: nil, dimensions: nil, separator: ',')
  init_logger(logger: logger, log_level: log_level)

  # guarantee existence of the cache before data gets loaded from index/import
  @dimensions_hash = Hash.new { |h, k| h[k] = {} }

  init_dimensions(dims, path: path, format: format, source: source, uri: uri, dimensions: dimensions, separator: separator)

  update_space_structures
end

  def cond(command = :print, index: nil, &block)
    case command
    when :set
      raise ArgumentError, "Block required" unless block_given?
      @conditions << block
      self
    when :unset
      raise ArgumentError, "Index of the condition required" unless index
      @conditions.delete_at(index)
    when :clear
      @conditions.clear
      self
    when :print
      return if @conditions.empty?
      @conditions.each_with_index { |cond, idx| puts "#{idx} | #{cond.source.gsub(/^.*?\s/, '')}" }
    else
      raise ArgumentError, "unknown condition command: #{command}"
    end
  end

def func(command = :print, *names, hide: false, progress: false, title: nil, order: nil, mode: :lazy, &block)
  case command

  when :add
    raise ArgumentError, "Function name required for :add" if names.empty?
    raise ArgumentError, "Block required for :add" unless block_given?
    @logger.warn "You are adding #{names.size} identical functions" if names.size > 1

    names.each do |name|
      add_function(name, order: order, &block)
      @function_hidden.delete(name.to_sym)
      @function_hidden << name.to_sym if hide
    end

  when :del
    raise ArgumentError, "Function name(s) required for :del" if names.empty?
    names.each do |name|
      remove_function(name)
    end

  when :print
    if @derived.empty?
      puts "(no functions defined)"
    else
      target_names = names.map(&:to_sym)
      functions_found = target_names.empty? ? @derived : @derived.slice(*target_names)
      functions_missing = target_names.empty? ? [] : target_names - @derived.keys

      functions_found.each do |fname, fblock|
        if fblock == :materialized
          body = "[MATERIALIZED AGGREGATE]"
        else
          source = fblock.source rescue '(source unavailable)'
          body = source.sub(/^.*?\s(?=(\{|\bdo\b))/, '').strip
        end

        order = ""
        if @order.value?(fname.to_sym)
          case @order.key(fname.to_sym)
          when :first
            order = " [FIRST]"
          when :last
            order = " [LAST]"
          end
        end
        puts "  #{fname.inspect.ljust(12)}| #{body}#{@function_hidden.include?(fname) ? ' [HIDDEN]' : ''}#{order}"
      end

      functions_missing.each { |fname| puts "#{fname.inspect.ljust(12)}| (no function defined)" }
    end

  when :run
    target_names = names.map(&:to_sym)
    functions_missing = target_names.empty? ? [] : target_names - @derived.keys
    raise ArgumentError, "No function(s) defined: #{functions_missing.join(', ')}" unless functions_missing.empty?

    functions_found = target_names.empty? ? @derived : @derived.slice(*target_names)
    run_title = if !title.nil?
                  title
                elsif progress
                  "Computing function(s)"
                else
                  nil
                end
    cartesian(progress: progress, title: run_title) { |v| functions_update_value(vector: v, functions: functions_found, mode: mode) }
  else
    raise ArgumentError, "Unknown command for function: #{command.inspect}"
  end
end

def cartesian(dims = nil, lazy: false, progress: false, title: nil)

  # process edge cases and initialize data structures
  return to_enum(:cartesian, dims, lazy: lazy) unless block_given?
  dimensions = dims || @dimensions
  return nil unless dimensions.is_a?(Hash)

  # create actual cartesian product as iterator of all combinations
  values = dimension_values(dimensions)
  enum = lazy_cartesian_product(values)
  space = lazy ? enum.lazy : enum

  # title, if specified, automatically enables progress bar
  progress_flag = !title.nil? || progress
  bar_title = title || "Iterating over parameter space"

  # visualize progress bar, if requested
  bar = progress_flag ? ProgressBar.create(title: bar_title, total: self.size, format: '%t [%B] %p%% %e') : nil

  target_struct = if dims.nil? || dimensions.equal?(@dimensions)
                    @struct
                  else
                    Struct.new(*dimensions.keys).tap { |sc| sc.include(FlexOutput) }
                  end

  space.each do |combination|
    # create current vector as Struct
    vector = target_struct.new(*combination)
    # skip current vector if it doesn't respect space conditions
    next unless fit?(vector)

    # guarantee that functions can refer to one another within cartesian block with per-vector memoization
    decorate_point(vector)

    # process current vector as Struct
    yield vector

    # update progress bar, if it's enabled
    bar&.increment
  end
end

  # check if `v` is a valid vector in parameter space, with respect to space conditions
  # vector can be Struct, Hash, or Array. If it's Array, then order of dimensions is assumed from parameter space
  def valid?(v)
    return false unless vector_consistent?(v)
    return false unless vector_to_hash!(v).each_pair.all? { |dim, val| @dimensions[dim].include?(val) }
    fit?(v)
  end

def fit?(v)
  return false unless vector_consistent?(v)
  st = vector_to_struct!(v)
  decorate_point(st)
  @conditions.none? { |cond| !cond.call(st) }
end

def function(vector, function, substitute: 0)
  v_hash = vector_to(vector, :hash)
  fname = function.to_sym

  unless @function_results.key?(v_hash) && @function_results[v_hash].key?(fname)
    return substitute
  end

  val = @function_results[v_hash][fname]
  val.nil? ? substitute : val
end

# reads from target column using data source created by `index` method
def lookup(vector, target)
  return nil unless @index
  vec = vector_to(vector, :hash)
  return nil unless @index[vec]
  !@index[vec][target.to_sym].nil? ? @index[vec][target.to_sym] : @index[vec][target.to_s]
end

# creates cartesian space and index from URI
# index is a hash that maps { dim1: value1, ..., dimN: valueN} to a row of the data source
def index(source:, uri:, dimensions:, separator: ',')
  @index = {}
  @dimensions ||= {}
  dimensions.each do |dim|
    @dimensions[dim.to_sym] ||= []
  end

  case source
  when :csv
    require 'csv'
    table = CSV.read(uri, headers: true, header_converters: :symbol, col_sep: separator, strip: true)

    table.each do |row|
      key = dimensions.each_with_object({}) do |dim, hash|
        dim_sym = dim.to_sym
        value = row[dim_sym].to_s.strip
        unless @dimensions_hash[dim_sym][value]
          @dimensions[dim_sym] << value
          @dimensions_hash[dim_sym][value] = true
        end
        hash[dim_sym] = value
      end
      @index[key] = row
    end
  when :xlsx
    require 'roo'

    xlsx = Roo::Excelx.new(uri)
    sheet = xlsx.sheet(0)

    data = sheet.parse(headers: true)
    data.shift
    data.each do |row|
      next if row.values.all?(&:nil?)

      key = dimensions.each_with_object({}) do |dim, hash|
        value = row[dim.to_s].to_s.strip
        dim_sym = dim.to_sym
        unless @dimensions_hash[dim_sym][value]
          @dimensions[dim_sym] << value
          @dimensions_hash[dim_sym][value] = true
        end
        hash[dim_sym] = value
      end
      @index[key] = row
    end
  else
    raise ArgumentError, "Unknown source type #{source}"
  end

  self
end

def source(command, vector: nil, target: nil)
  case command
  when :read
    return nil if vector.nil? || (vector.respond_to?(:empty?) && vector.empty?) || target.nil?
    lookup(vector, target)
  else
    raise ArgumentError, "Unknown data command `#{command}`"
  end
end

  # convert Struct, Hash, or Array vector to target representation with consistency checks
  def vector_to(v, type)
    unless vector_consistent?(v)
      raise ArgumentError, "Vector #{v.inspect} is inconsistent with space dimensions #{@names.inspect}"
    end

    case type
    when :hash
      vector_to_hash!(v)
    when :struct
      vector_to_struct!(v)
    when :array
      vector_to_struct!(v).to_a
    else
      raise ArgumentError, "Incorrect target type for vector conversion: #{type}"
    end
  end

def dim(command, *dims)
  case command
  when :add
    dims.each do |d|
      raise ArgumentError, "Incorrect description of the dimensions #{dims.inspect}, must be Hash" unless d.is_a?(Hash)
      @dimensions.update(d)
    end
    update_space_structures
  when :del
    dims.each do |dim|
      raise ArgumentError, "Incorrect dimension name #{dim.inspect}, must be Symbol" unless dim.is_a?(Symbol)
      @dimensions.delete(dim)
    end
    update_space_structures
  else
    raise ArgumentError, "Incorrect dimension command: #{command}"
  end
end

def fold(*dims_to_fold, mode: :flat, func: nil, &block)
  raise ArgumentError, "Block required for fold" unless block_given?
  raise ArgumentError, "No dimensions specified for fold" if dims_to_fold.empty?
  raise ArgumentError, "Unknown folding mode `#{mode}`" unless [:flat, :cascade, :hash].include?(mode)

  dims_to_fold = dims_to_fold.map(&:to_sym).uniq
  missing_dims = dims_to_fold - @names
  raise ArgumentError, "Dimensions not found: #{missing_dims.join(', ')}" unless missing_dims.empty?

  remaining_dims_keys = @names - dims_to_fold
  if remaining_dims_keys.empty?
    raise ArgumentError, "Cannot fold all dimensions (#{dims_to_fold.join(', ')}): at least one dimension must remain"
  end

  targets = func ? Array(func).map(&:to_sym) : @derived.keys
  raise ArgumentError, "No functions defined to fold" if targets.empty?
  missing_funcs = targets - @derived.keys
  raise ArgumentError, "Functions not found: #{missing_funcs.join(', ')}" unless missing_funcs.empty?

  # Lazily compute target functions if not computed yet
  if @function_results.empty? && targets.any? { |t| @derived[t] != :materialized }
    self.func(:run, *targets, progress: false)
  end

  # MODE: CASCADE
  if mode == :cascade
    current_space = self
    dims_to_fold.each do |dim_name|
      current_space = current_space.fold(dim_name, mode: :flat, func: targets, &block)
    end
    return current_space
  end

  # MODES: FLAT OR HASH
  grouped_data = {}

  @function_results.each do |v_hash, funcs_data|
    next unless fit?(v_hash)

    remaining_key = v_hash.slice(*remaining_dims_keys)
    folded_coords = dims_to_fold.map { |d| v_hash[d] } if mode == :hash

    grouped_data[remaining_key] ||= {}

    targets.each do |f|
      if mode == :hash
        grouped_data[remaining_key][f] ||= {}
        grouped_data[remaining_key][f][folded_coords] = funcs_data[f]
      else
        grouped_data[remaining_key][f] ||= []
        grouped_data[remaining_key][f] << funcs_data[f]
      end
    end
  end

  new_function_results = {}
  grouped_data.each do |rem_key, funcs_hash|
    new_function_results[rem_key] = {}
    targets.each do |f|
      new_function_results[rem_key][f] = yield(funcs_hash[f], f)
    end
  end

  remaining_dims_hash = @dimensions.slice(*remaining_dims_keys)
  child_space = self.class.new(remaining_dims_hash, logger: @logger, log_level: @logger.level)

  # Preserve conditions that only depend on remaining dimensions
  @conditions.each do |cond_block|
    deps = dimension_deps(cond_block, dims_to_fold)
    child_space.cond(:set, &cond_block) if deps.empty?
  end

  child_space.send(:inject_materialized_data!, new_function_results)

  child_space
end

# create a child space as a slice of given dimensions (that is, same dimensions but reduced values on given dimensions)
def where(hash_filters = {}, **kw_filters)
  filters = (hash_filters || {}).merge(kw_filters)

  raise ArgumentError, "No filters provided" if filters.empty?
  filters = filters.transform_keys(&:to_sym)

  missing_dims = filters.keys - @names
  raise ArgumentError, "Dimensions not found: #{missing_dims.join(', ')}" unless missing_dims.empty?

  # Step 1: slice dimensional values and validate non-empty match
  new_dimensions = {}
  @dimensions.each do |dim_name, values|
    if filters.key?(dim_name)
      condition = filters[dim_name]
      matched_values = values.select { |val| match_where_condition?(val, condition) }
      if matched_values.empty?
        raise ArgumentError, "Filter for dimension `#{dim_name}` matched no values"
      end
      new_dimensions[dim_name] = matched_values
    else
      new_dimensions[dim_name] = values.dup
    end
  end

  # Step 2: slice computed function values while respecting parent conditions
  new_function_results = {}
  @function_results.each do |v_hash, funcs_data|
    next unless fit?(v_hash)

    match = filters.all? { |dim, condition| match_where_condition?(v_hash[dim], condition) }
    new_function_results[v_hash] = funcs_data.dup if match
  end

  # Create child space with the sliced dimensions and preserve parent conditions
  child_space = self.class.new(new_dimensions, logger: @logger, log_level: @logger.level)
  @conditions.each { |cond_block| child_space.cond(:set, &cond_block) }

  if !new_function_results.empty?
    child_space.send(:inject_materialized_data!, new_function_results)
  elsif !@derived.empty?
    # Copy uncomputed function definitions when slicing before func(:run)
    @derived.each do |fname, fblock|
      next if fblock == :materialized
      ord = @order.key(fname)
      hide_flag = @function_hidden.include?(fname)
      child_space.func(:add, fname, hide: hide_flag, order: ord, &fblock)
    end
  end

  child_space
end



private

def match_where_condition?(val, condition)
  case condition
  when Range
    return false if val.nil?
    val_numeric = Float(val) rescue nil
    if val_numeric && condition.begin.is_a?(Numeric)
      condition.cover?(val_numeric)
    else
      condition.cover?(val) || condition.cover?(val.to_s)
    end
  when Array
    condition.any? { |item| match_scalar_where_value?(val, item) }
  when Proc
    condition.call(val)
  else
    match_scalar_where_value?(val, condition)
  end
end

def match_scalar_where_value?(val, expected)
  return val.nil? if expected.nil?
  return false if val.nil?
  return true if val == expected

  # Support matching numeric filter against CSV/XLSX string dimension (e.g. "20" vs 20) without equating nil and ""
  if val.is_a?(String) && (expected.is_a?(Numeric) || expected.is_a?(Symbol))
    val == expected.to_s
  elsif expected.is_a?(String) && (val.is_a?(Numeric) || val.is_a?(Symbol))
    val.to_s == expected
  else
    false
  end
end

def lazy_cartesian_product(values)
  return Enumerator.product(*values) if Enumerator.respond_to?(:product)

  Enumerator.new do |yielder|
    if values.empty?
      yielder << []
    elsif values.none?(&:empty?)
      recurse = lambda do |idx, prefix|
        if idx == values.size
          yielder << prefix.dup
        else
          values[idx].each do |item|
            prefix.push(item)
            recurse.call(idx + 1, prefix)
            prefix.pop
          end
        end
      end
      recurse.call(0, [])
    end
  end
end

def check_dimension_deps(dimension_names)
  @derived.each do |func, body|
    deps = dimension_deps(body, dimension_names)
    @logger.warn "Function `#{func}` depends on removed dimension(s): #{deps.join(', ')}" unless deps.empty?
  end

  @conditions.each_with_index do |body, index|
    deps = dimension_deps(body, dimension_names)
    @logger.warn "Condition ##{index} depends on removed dimension(s): #{deps.join(', ')}" unless deps.empty?
  end
end

def dimension_deps(block, dimension_names)
  return [] if block == :materialized || !block.respond_to?(:parameters)

  require 'ast'

  ast = RubyVM::AbstractSyntaxTree.of(block) rescue nil
  return [] unless ast

  iterator_var_name = block.parameters.first&.last
  return [] unless iterator_var_name

  found_dimensions = []

  search = ->(node) do
    return unless node.is_a?(RubyVM::AbstractSyntaxTree::Node)

    if node.type == :CALL
      receiver = node.children[0]
      method_name = node.children[1]

      is_iterator_receiver = receiver &&
                             receiver.is_a?(RubyVM::AbstractSyntaxTree::Node) &&
                             [:LVAR, :DVAR].include?(receiver.type) &&
                             receiver.children[0] == iterator_var_name

      if is_iterator_receiver && dimension_names.include?(method_name)
        found_dimensions << method_name
      end
    end

    node.children.each { |child| search.call(child) }
  end

  search.call(ast)

  found_dimensions.uniq
end

# if dimensions were changed, update hash of function results, accordingly
def function_results_immerse
  return if @function_results.empty?

  change = @function_results.first.first.size - @dimensiality

  return if change == 0

  if change > 0
    removed_dimensions = @function_results.first.first.keys - @names
    check_dimension_deps(removed_dimensions)
    @function_results.transform_keys! { |vector| vector.except(*removed_dimensions) }
  else
    new_dimensions = @names - @function_results.first.first.keys
    new_first_values = @dimensions.slice(*new_dimensions).transform_values(&:first)
    @function_results.transform_keys! { |vector| vector.merge(new_first_values) }
  end
end

# For a given subset of space functions, update their values in a given vector
def functions_update_value(vector:, functions:, mode:)
  v = vector_to(vector, :hash)
  @function_results[v] ||= {}
  results = @function_results[v]

  if mode == :enforce
    functions.each do |fname, block|
      results.delete(fname) unless block == :materialized
    end
  end

  functions.each do |fname, block|
    case mode
    when :enforce
      results[fname] = block.call(vector) unless block == :materialized

    when :reuse
      unless results.key?(fname)
        raise ArgumentError, "Compute mode #{mode} requires function #{fname} to have value in #{v.inspect}"
      end

    when :lazy
      if !results.key?(fname) && block != :materialized
        results[fname] = block.call(vector)
      end

    else
      raise ArgumentError, "Incorrect computing mode #{mode.inspect}"
    end

    ensure_dimension_width(fname, results[fname])
  end
end

def update_space_structures
  update_dimensional_structures
  update_conditional_structures
  update_functional_structures
end

def init_logger(logger:, log_level:)
  @logger = logger || Logger.new($stdout)
  @logger.level = log_level

  @logger.formatter = proc do |severity, _datetime, _progname, msg|
    "#{severity}: #{msg}\n"
  end
end

def init_dimensions(dims, path:, format:, source:, uri:, dimensions:, separator:)
  if dims && path
    raise ArgumentError, "Cannot specify both dimensions and path to dimensions"
  elsif dims
    @dimensions = dims
  elsif path
    import(path, format: format)
  else
    raise ArgumentError, "Missing data source type" if source.nil? || source.to_s.empty?
    raise ArgumentError, "Missing data URI" if uri.nil? || uri.to_s.empty?
    raise ArgumentError, "Missing data dimensions" if dimensions.nil? || dimensions.empty?
    index(source: source, uri: uri, dimensions: dimensions, separator: separator)
  end
end

def update_dimensional_structures
  @dimensions = normalize_dimensions(@dimensions)

  @dimensions_hash ||= Hash.new { |h, k| h[k] = {} }

  @levels = dimension_values(@dimensions)
  @raw_size = @levels.map(&:size).inject(1, :*)
  @names = @dimensions.keys
  @default_width = 10

  if @dimension_widths.nil?
    @dimension_widths = @names.zip(dimension_widths).to_h
  else
    @dimension_widths.update(@names.zip(dimension_widths).to_h)
  end

  @struct = Struct.new(*@names).tap { |sc| sc.include(FlexOutput) }
  @dimensiality = @names.size
end

def update_conditional_structures
  @conditions ||= []
end

def update_functional_structures
  @derived ||= {}
  @order ||= { first: nil, last: nil }
  @function_results ||= {}
  function_results_immerse
  @function_hidden ||= Set.new
end

def dimension_widths
  @dimensions.map do |dim, values|
    ([dim.to_s] + values).inject(0) do |max, e|
      len = e.to_s.length
      len > max ? len : max
    end
  end
end

def ensure_dimension_width(name, value = nil)
  raise ArgumentError, "Dimension name is empty" unless name

  key = name.to_sym
  min_header = [key.to_s.size, @default_width || 10].max
  @dimension_widths[key] ||= min_header

  unless value.nil?
    val_len = value.is_a?(String) ? value.size : value.inspect.size
    @dimension_widths[key] = val_len if val_len > @dimension_widths[key]
  end
end

  def normalize_dimensions(dimensions)
    raise ArgumentError, "Dimensions must be a Hash" unless dimensions.is_a?(Hash)
    dimensions.each_with_object({}) do |(k, values), acc|
      acc[k.to_sym] = values.is_a?(Enumerable) && !values.is_a?(String) ? values.to_a : [values]
    end
  end

  def dimension_values(dimensions)
    dimensions.map do |dim_name, dim|
      arr = dim.is_a?(Enumerable) && !dim.is_a?(String) ? dim.to_a : [dim]
      raise ArgumentError, "Dimension cannot be empty: `#{dim_name}`" if arr.empty?
      arr
    end
  end

  def add_function(name, order: nil, &block)
    raise ArgumentError, "Block required" unless block_given?
    sym = name.to_sym
    if reserved_function_names.include?(sym)
      raise ArgumentError, "Function name '#{name}' has been already added"
    elsif reserved_struct_names.include?(sym)
      raise ArgumentError, "Name '#{name}' has been reserved for internal method, you can't use it for a function"
    end
    if order == :last
      @derived[sym] = block
      @order[:last] = sym
    elsif order == :first
      @derived = { sym => block }.merge(@derived)
      @order[:first] = sym
    elsif order.nil?
      if !@order[:last].nil?
        last_name = @order[:last]
        last_body = @derived[last_name]
        @derived.delete(last_name)
        @derived[sym] = block
        @derived[last_name] = last_body
      else
        @derived[sym] = block
      end
    else
      raise ArgumentError, "unknown function order '#{order}'"
    end
    ensure_dimension_width(sym)
  end

  def remove_function(name)
    sym = name.to_sym
    @derived.delete(sym)
    @order[:last] = nil if @order[:last] == sym
    @order[:first] = nil if @order[:first] == sym
  end

  def reserved_struct_names
    (Struct.new(:dummy).methods(false) + Struct.new(:dummy).instance_methods(false)).uniq
  end

  def reserved_function_names
    (self.methods + self.class.instance_methods(false)).uniq
  end

  def decorate_point(v)
    core = self
    @derived&.each do |name, block|
      v.define_singleton_method(name) do
        core.send(:evaluate_point_function, v, name, block)
      end
    end
    v
  end

  def evaluate_point_function(v, name, block)
    if v.members == @names
      v_h = vector_to_hash!(v)
      if @function_results.key?(v_h) && @function_results[v_h].key?(name)
        return @function_results[v_h][name]
      end
      return nil if block == :materialized

      val = block.call(v)
      @function_results[v_h] ||= {}
      @function_results[v_h][name] = val
      ensure_dimension_width(name, val)
      val
    else
      return nil if block == :materialized
      block.call(v)
    end
  end

  def log
    @logger
  end

  def vector_to_hash!(v)
    if v.is_a?(Hash)
      @names.each_with_object({}) do |n, h|
        h[n] = v.key?(n) ? v[n] : v[n.to_s]
      end
    elsif v.is_a?(Array)
      @names.zip(v).to_h
    elsif v.is_a?(Struct)
      v.members.zip(v.values).to_h
    else
      raise ArgumentError, "Incorrect vector type `#{v.class}`"
    end
  end

  def vector_to_struct!(v)
    if v.is_a?(Struct) && v.class == @struct
      v
    elsif v.is_a?(Struct)
      h = v.members.zip(v.values).to_h
      @struct.new(*@names.map { |n| h[n] })
    elsif v.is_a?(Array)
      @struct.new(*v)
    elsif v.is_a?(Hash)
      @struct.new(*@names.map { |n| v.key?(n) ? v[n] : v[n.to_s] })
    else
      raise ArgumentError, "Incorrect vector type `#{v.class}`"
    end
  end

  def vector_consistent?(v)
    case v
    when Array
      v.size == @dimensiality
    when Struct
      v.members.size == @dimensiality && v.members.to_set == @names.to_set
    when Hash
      v.size == @dimensiality && v.keys.map(&:to_sym).to_set == @names.to_set
    else
      false
    end
  end

def inject_materialized_data!(data_hash)
  @function_results = data_hash

  return if data_hash.empty?

  functions = data_hash.first.last.keys

  functions.each do |func_name|
    @derived[func_name] = :materialized
    @function_hidden.delete(func_name)
    ensure_dimension_width(func_name)
  end

  data_hash.each do |_vector, funcs|
    funcs.each do |f_name, f_val|
      ensure_dimension_width(f_name, f_val)
    end
  end
end

end
