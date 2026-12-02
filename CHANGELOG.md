# Changelog

## 2.1.2 - 2026-12-01
### Fixed
- Fixed `FlexCartesian::VERSION` loading and resolved `module` vs `class` declaration conflict in `lib/version.rb`
- Restored silent execution when `func(:run, progress: false)` is called without an explicit progress bar title
- Added per-vector memoization when functions reference upstream functions (`v.<func>`) inside `cartesian` and `func(:run)`
- Fixed materialized aggregate functions (`.fold` / `.where`) when accessed via `cartesian` vectors, `value`, or `dim(:del)` AST inspection
- Preserved parent space `@conditions` and type-safe filter matching in `.where`
- Fixed `FlexCartesianUtilities#value` cache lookup, `vector_to_struct!` key ordering on `Hash` inputs, boolean `valid?` checks, and `ensure_dimension_width` max-width tracking
- Fixed schema refresh on repeated `.import`, `Symbol` support in `YAML.safe_load`, `limit:` handling in `.output`, and trailing delimiter in `table_output` CSV export
- Fixed `nil` handling in `Stdlib` numeric helpers and multi-function HTML `<title>` formatting in `.visualize`
- Preserved Ruby `>= 3.0` compatibility (`Enumerator.product` fallback, `Morris::Edge` keyword initialization, and `roo ~> 2.10` constraint)

## 2.1.0 - 2026
### Fixed
- More concise semantics of multiple formatting flags
### Added
- Method .fold for the transformation of space functions against folded dimensions
- .fold supports three folding modes for mult-dimensional folding
- Method .where for the slicing of a space

## 2.0.1 - 2026-06-20
### Added
- Dynamic dimensions (adding/removing)
- Interactive HTML heatmaps
- Connecting parameter space to external data sources
- Enhanced and more robust Morris analysis

## 2.0.0.beta - 2026-06-17
### Fixed
- Performance scalability on large spaces

## 1.3.1 - 2025-09-03
### Fixed
- CSV format expects separator to be one of ";" or "," otherwise enforces ";"

## 1.3.0 - 2025-08-19
### Added
- Export to CSV format
- Export to Markdown format
- Import from JSON
- Import from YAML

## 1.2.2 - 2025-07-28
### Fixed
- Minor bugs in tabular alignment

## 1.2.1 - 2025-07-27
### Added
- Ordering of functions (`:first` and `:last`)

## 1.2 - 2025-07-22
### Added
- Hidden functions (`hide: true`)
- Tabular `output` method

## 1.1 - 2025-07-22
### Added
- User-defined functions (`func`)
- Space conditions (`cond`)

## 1.0 - 2025-07-14
### Added
- Initial release of FlexCartesian enumerator
