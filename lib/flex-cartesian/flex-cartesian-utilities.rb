require 'set'

module FlexCartesianUtilities

  # vector commands
  def vector(command:, vector:, dimension: nil, offset: 1)
    v_hash = vector_to(vector, :hash)

    case command
    when :index
      if dimension.nil?
        @names.map { |dim| vector(command: :index, vector: v_hash, dimension: dim) }
      else
        dim_sym = dimension.to_sym
        levels = @dimensions[dim_sym]
        raise ArgumentError, "Incorrect dimension name: #{dimension}" unless levels
        levels.index(v_hash[dim_sym])
      end
    when :shift
      return nil if dimension.nil?
      dim_sym = dimension.to_sym
      idx = vector(command: :index, vector: v_hash, dimension: dim_sym)
      return nil unless idx
      target_idx = idx + offset
      target_idx >= 0 ? @dimensions[dim_sym][target_idx] : nil
    else
      raise ArgumentError, "Incorrect vector command #{command}"
    end
  end

  # obtain value of the given function on a given vector from parameter space
  # modes:
  # :enforce - recompute function value
  # :reuse - fetch previously computed value or raise error if missing
  # :lazy - compute if missing, otherwise reuse precomputed value
  def value(v, function:, mode: :lazy)
    fname = function.to_sym
    raise ArgumentError, "Unknown function: #{fname}" unless @derived.key?(fname)

    v_struct = vector_to(v, :struct)
    decorate_point(v_struct)
    v_hash = vector_to(v, :hash)

    @function_results[v_hash] ||= {}
    has_cached = @function_results[v_hash].key?(fname)
    cached_val = @function_results[v_hash][fname]
    fblock = @derived[fname]

    case mode
    when :reuse
      raise ArgumentError, "Value of #{fname} function is missing on #{v_hash.inspect} vector" if !has_cached || cached_val.nil?
      cached_val
    when :enforce
      return cached_val if fblock == :materialized
      new_res = fblock.call(v_struct)
      @function_results[v_hash][fname] = new_res
      ensure_dimension_width(fname, new_res)
      new_res
    when :lazy
      if !has_cached || cached_val.nil?
        return cached_val if fblock == :materialized
        new_res = fblock.call(v_struct)
        @function_results[v_hash][fname] = new_res
        ensure_dimension_width(fname, new_res)
        new_res
      else
        cached_val
      end
    else
      raise ArgumentError, "Incorrect function recompute mode: #{mode}"
    end
  end

  # Return number of combinations in parameter space, with respect to conditions
  def size
    return 0 unless @dimensions.is_a?(Hash)

    if @conditions.empty?
      values = @dimensions.values.map { |dim| dim.is_a?(Enumerable) && !dim.is_a?(String) ? dim.to_a : [dim] }
      return 0 if values.any?(&:empty?)
      values.map(&:size).inject(1, :*)
    else
      count = 0
      cartesian { |_v| count += 1 }
      count
    end
  end

  # Convert first `limit` combinations of parameter space to array of coordinate arrays,
  # or convert a single valid vector in parameter space to coordinate array
  def to_a(data = nil, limit: nil)
    if data.nil?
      result = []
      cartesian do |v|
        result << v.to_a
        break if limit && result.size >= limit
      end
      return result
    end

    raise ArgumentError, "Invalid vector #{data.inspect}" unless valid?(data)
    vector_to(data, :struct).to_a
  end

end
