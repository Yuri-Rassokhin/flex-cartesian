# FlexCartesian 2.1.1 Automated Test Suite

A complete collection of unit and integration tests built on standard `Minitest`, covering the entire feature set of release `2.1.1` and guarding against all 17 fixed bugs.

## Suite Structure

* `test/test_helper.rb` — shared polyfill-free test helper (`STDOUT` file-descriptor capture and on-the-fly minimal `.xlsx` workbook generation for `roo` tests).
* `test/core_space_and_iterators_test.rb` — `FlexCartesian::VERSION` constant, space initialization, readers (`names`, `levels`, `values`, `dimensions`, `dimensiality`/`dimensionality`, `size`, `raw_size`), lazy iteration across a `10^6`-combination space, `to_a`, `vector_to` (including `Hash` inputs with arbitrary key ordering), `valid?`/`fit?` boolean predicates, and `vector(:index / :shift)`.
* `test/conditions_and_functions_test.rb` — space conditions `cond(:set / :unset / :clear / :print)`, `:first`/`:last` function execution ordering, hidden functions (`hide: true`), per-vector memoization for chained dependent functions (`1` call per vector instead of redundant re-evaluation cascades), `:lazy`/`:reuse`/`:enforce` compute modes, the `value` utility, and silent execution when `progress: false`.
* `test/dynamic_dimensions_and_sources_test.rb` — dynamic dimension addition and removal via `dim(:add / :del)` with result immersion and AST dependency diagnostics, external `:csv` and `:xlsx` (`roo`) data sources, symbol-keyed JSON/YAML export/import roundtrips, and live schema refresh on repeated `.import`.
* `test/folding_slicing_and_stdlib_test.rb` — `.fold` dimensional reduction in `:flat`, `:cascade`, and `:hash` modes (including automatic evaluation of uncomputed functions), materialized aggregate usage inside `cartesian`, `value`, `func(:print)`, and `dim(:del)`, `.where` subspace slicing with preserved parent `@conditions`, and `Stdlib` helpers (`average`, `max`, `min` with `nil` filtering, and `add_timing`).
* `test/io_visualization_and_morris_test.rb` — tabular output (Plain, Markdown, CSV, `limit:`, maximum column width preservation), interactive `.visualize` HTML surface plots (HTML escaping and clean `<title>` formatting for function arrays), and the Morris sensitivity analyzer (re-running across multiple target functions and clean CSV export without trailing delimiters).

## Setup and Execution

Copy the `test/` directory into the root of the `flex-cartesian` repository and add the test task to your `Rakefile`:

```ruby
require "rake"
require "bundler/gem_tasks"
require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "lib" << "test"
  t.test_files = FileList["test/**/*_test.rb"]
  t.verbose = true
end

task default: :test
```

Run the entire suite with a single command:

```bash
bundle exec rake test
# or directly without Bundler:
ruby -Ilib -e 'Dir.glob("./test/**/*_test.rb").sort.each { |f| require f }'
```
