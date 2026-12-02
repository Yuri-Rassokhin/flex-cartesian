# frozen_string_literal: true

require_relative 'test_helper'

class DynamicDimensionsAndSourcesTest < Minitest::Test
  include FlexCartesian211TestHelper

  def test_dynamic_dim_add_and_del_with_immersion_and_ast_warning
    log_buf = StringIO.new
    logger = Logger.new(log_buf)

    space = FlexCartesian.new({ a: [1, 2], b: [10, 20] }, logger: logger, log_level: Logger::WARN)
    space.func(:add, :ab_sum) { |v| v.a + v.b }
    space.func(:run)

    # Расширяем пространство новой осью :c — старые значения погружаются в c = :first_level
    space.dim(:add, { c: %i[first_level second_level] })
    assert_equal %i[a b c], space.names
    assert_equal 8, space.size
    assert_equal 11, space.function({ a: 1, b: 10, c: :first_level }, :ab_sum)
    assert_equal 0, space.function({ a: 1, b: 10, c: :second_level }, :ab_sum, substitute: 0)

    # Удаляем :b, от которой зависит функция :ab_sum -> пишется предупреждение в лог без аварийного SystemExit
    space.dim(:del, :b)
    assert_equal %i[a c], space.names
    assert_match(/depends on removed dimension\(s\): b/, log_buf.string)
  end

  def test_csv_source_indexing_and_lookup
    Dir.mktmpdir do |dir|
      csv_path = File.join(dir, 'pings.csv')
      File.write(csv_path, "target;size;ms\neu;64;11.2\neu;512;15.8\nus;64;82.1\nus;512;89.4\n")

      space = FlexCartesian.new(source: :csv, separator: ';', uri: csv_path, dimensions: %i[target size])
      assert_equal 4, space.size
      space.func(:add, :rtt) { |v| space.source(:read, vector: v, target: :ms).to_f }
      space.func(:run)

      assert_in_delta 15.8, space.function({ size: '512', target: 'eu' }, :rtt), 0.001
      assert_in_delta 82.1, space.function({ target: 'us', size: '64' }, :rtt), 0.001
    end
  end

  def test_xlsx_source_indexing_via_roo
    Dir.mktmpdir do |dir|
      xlsx_path = File.join(dir, 'yolo.xlsx')
      create_minimal_xlsx(
        xlsx_path,
        %w[iteration processes fps],
        [
          [1, 2, 44.5],
          [1, 4, 78.2],
          [2, 2, 45.1],
          [2, 4, 79.0]
        ]
      )

      space = FlexCartesian.new(source: :xlsx, uri: xlsx_path, dimensions: %i[iteration processes])
      assert_equal 4, space.size
      space.func(:add, :throughput) { |v| space.source(:read, vector: v, target: 'fps').to_f }
      space.func(:run)

      assert_in_delta 79.0, space.function({ iteration: '2', processes: '4' }, :throughput), 0.001
    end
  end

  def test_json_and_yaml_export_import_roundtrip_and_live_schema_refresh
    space = FlexCartesian.new({ alpha: [1, 2], beta: %w[x y] })

    Dir.mktmpdir do |dir|
      json_path = File.join(dir, 's1.json')
      yaml_path = File.join(dir, 's1.yaml')
      new_json  = File.join(dir, 's2.json')

      space.export(json_path, format: :json)
      space.export(yaml_path, format: :yaml)

      # Круговой экспорт/импорт YAML с символьными ключами (:alpha, :beta)
      from_yaml = FlexCartesian.new(path: yaml_path, format: :yaml)
      assert_equal %i[alpha beta], from_yaml.names
      assert_equal 4, from_yaml.size

      # Повторный импорт совершенно новой схемы в уже созданный экземпляр перестраивает @struct и @names
      File.write(new_json, JSON.generate({ p: [10, 20], q: [1, 2], r: ['z'] }))
      space.import(new_json, format: :json)

      assert_equal %i[p q r], space.names
      assert_equal 3, space.dimensionality
      assert_equal 4, space.size
      assert_equal [10, 1, 'z'], space.to_a(limit: 1).first
    end
  end
end
