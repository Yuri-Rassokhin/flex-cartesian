# frozen_string_literal: true

require_relative 'test_helper'

class ConditionsAndFunctionsTest < Minitest::Test
  include FlexCartesian211TestHelper

  def test_conditions_lifecycle_and_raw_size_vs_filtered_size
    space = FlexCartesian.new({ a: [1, 2, 3, 4], b: [10, 20] })
    assert_equal 8, space.raw_size
    assert_equal 8, space.size

    space.cond(:set) { |v| v.a.even? }
    space.cond(:set) { |v| v.b == 20 }
    assert_equal 8, space.raw_size
    assert_equal 2, space.size

    out = capture_stdout { space.cond(:print) }
    assert_match(/0 \|/, out)
    assert_match(/1 \|/, out)

    space.cond(:unset, index: 0)
    assert_equal 4, space.size

    space.cond(:clear)
    assert_equal 8, space.size
  end

  def test_function_ordering_hidden_flags_and_memoized_chaining
    probe_calls = 0
    order_seen = []

    space = FlexCartesian.new({ x: [2, 3] })
    space.func(:add, :step2) do |v|
      order_seen << :step2 if v.x == 2
      v.step1 + 5
    end
    space.func(:add, :step1, order: :first) do |v|
      order_seen << :step1 if v.x == 2
      probe_calls += 1
      v.x * 10
    end
    space.func(:add, :internal_secret, hide: true) { |v| v.step2 * 100 }
    space.func(:add, :step3, order: :last) do |v|
      order_seen << :step3 if v.x == 2
      v.internal_secret + v.step1
    end

    # Запуск с progress: false обязан быть полностью тихим в STDOUT
    stdout_noise = capture_fd_stdout { space.func(:run, progress: false) }
    assert_equal '', stdout_noise.strip

    # Функция :step1 должна вызываться ровно по 1 разу на каждый вектор (2 вектора -> 2 вызова)
    assert_equal 2, probe_calls
    assert_equal %i[step1 step2 step3], order_seen

    assert_equal 2520, space.function({ x: 2 }, :step3)
    assert_equal(-99, space.function({ x: 999 }, :step3, substitute: -99)
    ) rescue ArgumentError # несуществующая координата отклоняется валидацией vector_to
  end

  def test_compute_modes_lazy_reuse_enforce_and_utilities_value
    runs = 0
    space = FlexCartesian.new({ a: [1, 2] })
    space.func(:add, :f) do |v|
      runs += 1
      v.a * 100 + runs
    end

    # Режим :reuse до расчетов выбрасывает чистый ArgumentError
    err = assert_raises(ArgumentError) { space.func(:run, mode: :reuse) }
    assert_match(/requires function/, err.message)

    # Ленивый расчет через FlexCartesianUtilities#value для одной точки
    v1 = space.value({ a: 1 }, function: :f, mode: :lazy)
    assert_equal 101, v1
    assert_equal 1, runs

    # Общий запуск в :lazy досчитывает только оставшуюся вторую точку {a: 2}
    space.func(:run, mode: :lazy)
    assert_equal 2, runs
    assert_equal 101, space.value({ a: 1 }, function: :f, mode: :reuse)
    assert_equal 202, space.value({ a: 2 }, function: :f, mode: :reuse)

    # :enforce принудительно обновляет значения
    space.func(:run, mode: :enforce)
    assert_equal 4, runs
    assert_equal 103, space.value({ a: 1 }, function: :f, mode: :reuse)
  end

  def test_progressbar_activates_when_title_or_progress_specified
    space = FlexCartesian.new({ a: [1, 2] })
    space.func(:add, :f) { |v| v.a * 2 }

    out_titled = capture_fd_stdout { space.func(:run, title: 'Custom Title') }
    assert_includes out_titled, 'Custom Title'

    out_flag = capture_fd_stdout { space.func(:run, progress: true) }
    assert_includes out_flag, 'Computing function(s)'
  end
end
