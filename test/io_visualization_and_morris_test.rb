# frozen_string_literal: true

require_relative 'test_helper'

class IoVisualizationAndMorrisTest < Minitest::Test
  include FlexCartesian211TestHelper

  def test_output_formats_limit_and_max_column_width_preservation
    space = FlexCartesian.new({ x: [1, 2, 3, 4] })
    space.func(:add, :label) { |v| v.x == 1 ? 'VERY_WIDE_FIRST_ROW_STRING' : '0' }
    space.func(:run)

    Dir.mktmpdir do |dir|
      csv_path = File.join(dir, 'limited.csv')
      md_path  = File.join(dir, 'aligned.md')

      space.output(format: :csv, separator: ',', limit: 2, file: csv_path)
      csv_lines = File.read(csv_path).lines.map(&:strip)
      assert_equal 3, csv_lines.size # 1 заголовок + 2 строки данных по limit: 2
      assert_equal 'x,label', csv_lines[0]
      assert_equal '1,VERY_WIDE_FIRST_ROW_STRING', csv_lines[1]

      space.output(format: :markdown, file: md_path)
      md_lines = File.read(md_path).lines
      refute_match(/\e\[/, md_lines.join)
      sep_segments = md_lines[1].strip.split('|').reject(&:empty?)
      assert_operator sep_segments.last.length, :>=, 'VERY_WIDE_FIRST_ROW_STRING'.length
    end
  end

  def test_html_visualization_title_escaping_and_multi_surface_generation
    space = FlexCartesian.new({ x: [10, 20], y: [1, 2] })
    space.func(:add, :time) { |v| v.x + v.y }
    space.func(:add, :cap) { |_v| 25 }
    space.func(:run)

    Dir.mktmpdir do |dir|
      viz_path = File.join(dir, 'plot.html')
      space.visualize(
        x: :x,
        y: :y,
        func: %i[time cap],
        output: viz_path,
        name_prefix: 'PBB <Test>: ',
        show_legend: true
      )

      html = File.read(viz_path)
      assert_includes html, '<title>PBB &lt;Test&gt;: time, cap by x and y</title>'
      assert_includes html, '"name":"time"'
      assert_includes html, '"name":"cap"'
    end
  end

  def test_morris_analyzer_multi_function_reuse_and_clean_csv_export
    space = FlexCartesian.new({
      alpha: [1, 2, 3, 4, 5],
      beta: [10, 20, 30, 40],
      fixed: [1]
    })
    space.func(:add, :linear_alpha) { |v| v.alpha * 50.0 + v.beta * 0.1 }
    space.func(:add, :nonlinear_beta) { |v| (v.beta**2).to_f }
    space.func(:run)

    morris = space.analyzer(:morris, trajectories: 10, step: 0.25, seed: 42)
    assert_equal 'Morris sensitivity analysis', morris.name

    Dir.mktmpdir do |dir|
      csv1 = File.join(dir, 'm1.csv')
      csv2 = File.join(dir, 'm2.csv')

      # Проверяем повторное использование одного экземпляра Morris для двух разных функций и отсутствие висящей запятой в CSV
      morris.output(func: :linear_alpha, format: :csv, separator: ',', file: csv1)
      morris.output(func: :nonlinear_beta, format: :csv, separator: ',', file: csv2)

      lines1 = File.read(csv1).lines.map(&:strip)
      lines2 = File.read(csv2).lines.map(&:strip)

      assert_includes lines1.first, 'influence[linear_alpha]'
      assert_includes lines2.first, 'influence[nonlinear_beta]'
      refute lines1[1].end_with?(','), "Unexpected trailing comma in Morris CSV row: #{lines1[1]}"
      assert_match(/^alpha,/, lines1[1])
      assert_match(/^beta,/, lines2[1])
    end
  end
end
