# frozen_string_literal: true

require_relative 'test_helper'

class FoldingSlicingAndStdlibTest < Minitest::Test
  include FlexCartesian211TestHelper

  def build_space(run_functions: true)
    space = FlexCartesian.new({
      region: %w[eu us],
      tier: %i[free pro],
      iteration: [1, 2, 3]
    })
    space.func(:add, :latency) do |v|
      base = v.region == 'eu' ? 20.0 : 80.0
      bonus = v.tier == :pro ? -5.0 : 0.0
      base + bonus + v.iteration
    end
    space.func(:add, :jitter) { |v| v.iteration * 2.0 }
    space.func(:run) if run_functions
    space
  end

  def test_fold_flat_cascade_and_hash_modes_plus_auto_run
    # Проверяем автозапуск функций, если fold вызван до явного func(:run)
    uncomputed = build_space(run_functions: false)
    flat = uncomputed.fold(:iteration, mode: :flat, func: :latency) { |vals| Stdlib.average(vals) }
    assert_equal %i[region tier], flat.names
    assert_in_delta 22.0, flat.function({ region: 'eu', tier: :free }, :latency), 0.001
    assert_in_delta 77.0, flat.function({ region: 'us', tier: :pro }, :latency), 0.001

    # Режим :cascade по двум осям
    space = build_space
    cascaded = space.fold(:iteration, :tier, mode: :cascade, func: :latency) { |vals| Stdlib.min(vals) }
    assert_equal [:region], cascaded.names
    assert_in_delta 16.0, cascaded.function({ region: 'eu' }, :latency), 0.001
    assert_in_delta 76.0, cascaded.function({ region: 'us' }, :latency), 0.001

    # Режим :hash с доступом к свернутым координатам
    delta_space = space.fold(:tier, mode: :hash, func: :latency) do |coord_map, _fn|
      coord_map[[:free]] - coord_map[[:pro]]
    end
    assert_in_delta 5.0, delta_space.function({ region: 'eu', iteration: 2 }, :latency), 0.001

    # Попытка свернуть вообще все оси пространства выбрасывает осмысленный ArgumentError
    err = assert_raises(ArgumentError) do
      space.fold(:region, :tier, :iteration) { |vals| Stdlib.average(vals) }
    end
    assert_match(/Cannot fold all dimensions/, err.message)
  end

  def test_materialized_functions_work_in_cartesian_value_print_and_dim_del
    space = build_space
    folded = space.fold(:iteration, func: :latency) { |vals| Stdlib.average(vals) }

    # 1. Доступ к v.latency внутри cartesian и добавление новой функции поверх свернутого слепка
    collected = []
    folded.cartesian { |v| collected << v.latency }
    assert_equal [22.0, 17.0, 82.0, 77.0], collected

    folded.func(:add, :sla_margin) { |v| 100.0 - v.latency }
    folded.func(:run)
    assert_in_delta 83.0, folded.function({ region: 'eu', tier: :pro }, :sla_margin), 0.001

    # 2. Доступ через FlexCartesianUtilities#value
    assert_in_delta 77.0, folded.value({ region: 'us', tier: :pro }, function: :latency, mode: :reuse), 0.001

    # 3. Вывод через func(:print)
    printed = capture_stdout { folded.func(:print) }
    assert_includes printed, '[MATERIALIZED AGGREGATE]'

    # 4. Удаление оси на материализованном пространстве не ломает AST-анализатор
    folded.dim(:del, :tier)
    assert_equal [:region], folded.names
  end

  def test_where_slicing_preserves_conditions_and_handles_types_safely
    space = FlexCartesian.new({ a: [1, 2, 3], b: [1, 2, 3], tag: ['ok', ''] })
    space.cond(:set) { |v| v.a < v.b }
    space.func(:add, :sum) { |v| v.a + v.b }
    space.func(:run)
    # Допустимы 3 пары (1,2), (1,3), (2,3) * 2 тега = 6 точек
    assert_equal 6, space.size

    sliced = space.where(a: [1, 2], tag: 'ok')
    assert_equal 3, sliced.size
    assert_equal 3, sliced.function({ a: 1, b: 2, tag: 'ok' }, :sum)

    # Пустое совпадение фильтра выдает чистый ArgumentError с именем оси
    err = assert_raises(ArgumentError) { space.where(a: 999) }
    assert_includes err.message, 'matched no values'

    # Срез до вызова func(:run) переносит определения функций
    unrun = build_space(run_functions: false).where(region: 'eu', iteration: 2..3)
    unrun.func(:run)
    assert_equal 4, unrun.size
    assert_in_delta 17.0, unrun.function({ region: 'eu', tier: :pro, iteration: 2 }, :latency), 0.001
  end

  def test_stdlib_ignores_nils_and_validates_iteration_dimension
    assert_in_delta 15.0, Stdlib.average([10.0, nil, 20.0]), 0.001
    assert_in_delta 20.0, Stdlib.max([10.0, nil, 20.0]), 0.001
    assert_in_delta 10.0, Stdlib.min([10.0, nil, 20.0]), 0.001
    assert_in_delta(-1.0, Stdlib.min([nil, nil], default: -1.0), 0.001)

    no_iter = FlexCartesian.new({ a: [1, 2] })
    assert_raises(ArgumentError) { Stdlib.add_timing(no_iter, iteration: true) }

    with_iter = FlexCartesian.new({ a: [1, 2], iteration: [1, 2] })
    Stdlib.add_timing(with_iter, probe: true, pbb: true, iteration: true)
    with_iter.func(:run)
    assert_match(/\d{2}:\d{2}:\d{2} - \d{2}-\d{2}-\d{4}/, with_iter.function({ a: 1, iteration: 1 }, :time_iteration))
  end
end
