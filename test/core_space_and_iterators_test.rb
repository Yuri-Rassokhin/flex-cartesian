# frozen_string_literal: true

require_relative 'test_helper'

class CoreSpaceAndIteratorsTest < Minitest::Test
  include FlexCartesian211TestHelper

  def test_version_constant_and_no_module_class_conflict
    assert FlexCartesian.const_defined?(:VERSION)
    assert_equal '2.1.2.beta', FlexCartesian::VERSION
    require 'version'
  end

  def test_space_initialization_metadata_and_readers
    space = FlexCartesian.new({ a: 1..3, b: %w[x y], scalar: 42 })

    assert_equal %i[a b scalar], space.names
    assert_equal 3, space.dimensiality
    assert_equal 3, space.dimensionality
    assert_equal [[1, 2, 3], %w[x y], [42]], space.levels
    assert_equal space.levels, space.values
    assert_equal({ a: [1, 2, 3], b: %w[x y], scalar: [42] }, space.dimensions)
    assert_equal 6, space.raw_size
    assert_equal 6, space.size
  end

  def test_initialization_validation_errors
    err_missing = assert_raises(ArgumentError) { FlexCartesian.new }
    assert_match(/Missing data source type/, err_missing.message)

    err_both = assert_raises(ArgumentError) { FlexCartesian.new({ a: [1] }, path: 'foo.json') }
    assert_match(/Cannot specify both/, err_both.message)

    err_empty = assert_raises(ArgumentError) { FlexCartesian.new({ good: [1], bad_axis: [] }) }
    assert_includes err_empty.message, 'bad_axis'
  end

  def test_lazy_cartesian_enumeration_on_million_point_space
    space = FlexCartesian.new({ d1: 1..100, d2: 1..100, d3: 1..100 })
    assert_equal 1_000_000, space.size

    first_four = space.cartesian(lazy: true).take(4).map(&:to_a)
    assert_equal [[1, 1, 1], [1, 1, 2], [1, 1, 3], [1, 1, 4]], first_four
  end

  def test_to_a_returns_coordinate_arrays_and_converts_single_vectors
    space = FlexCartesian.new({ a: [10, 20], b: %w[u v] })

    assert_equal [[10, 'u'], [10, 'v']], space.to_a(limit: 2)
    assert_equal [20, 'v'], space.to_a({ b: 'v', a: 20 })
    assert_equal [10, 'v'], space.to_a([10, 'v'])
    assert_raises(ArgumentError) { space.to_a({ a: 999, b: 'u' }) }
  end

  def test_vector_to_preserves_dimension_alignment_for_out_of_order_hash
    space = FlexCartesian.new({ first_dim: [1, 2], second_dim: [100, 200] })

    st = space.vector_to({ second_dim: 200, first_dim: 1 }, :struct)
    assert_equal 1, st.first_dim
    assert_equal 200, st.second_dim

    assert_equal({ first_dim: 1, second_dim: 200 }, space.vector_to([1, 200], :hash))
    assert_equal [1, 200], space.vector_to({ second_dim: 200, first_dim: 1 }, :array)
  end

  def test_valid_and_fit_are_pure_boolean_predicates
    space = FlexCartesian.new({ a: [1, 2], b: [10, 20] })
    space.cond(:set) { |v| v.a + v.b > 11 }

    assert space.valid?({ a: 2, b: 10 })
    refute space.valid?({ a: 1, b: 10 }) # нарушает условие
    refute space.valid?({ a: 99, b: 20 }) # вне уровней оси
    refute space.valid?([1]) # неверная размерность
    refute space.valid?(Struct.new(:a, :wrong).new(1, 20))
    refute space.valid?('not_a_vector')
    refute space.valid?(nil)
  end

  def test_vector_index_and_shift_utilities_including_negative_bounds
    space = FlexCartesian.new({ a: [10, 20, 30], b: %i[low high] })

    assert_equal [1, 0], space.vector(command: :index, vector: [20, :low])
    assert_equal 30, space.vector(command: :shift, vector: { a: 10, b: :low }, dimension: :a, offset: 2)
    assert_nil space.vector(command: :shift, vector: { a: 10, b: :low }, dimension: :a, offset: -1)
    assert_nil space.vector(command: :shift, vector: { a: 30, b: :low }, dimension: :a, offset: 1)
  end
end
