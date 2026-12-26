# Excel prototype for Cmpl Studio

Shows that cmpl and Cmpl Studio can share one C++ library for XlsData, on the desktop and in the browser. It is a test, not a part of the released app.

| Part | Task |
| --- | --- |
| `native/xlsdata.cpp` | XlsData logic: needed cell ranges, CmplData, cells of the solution. Knows no Excel files. |
| `native/xlswrite.cpp` | Writes cells into an existing `.xlsx` file with OpenXLSX and leaves the rest untouched. |
| `lib/xlsdata_ffi.dart`, `lib/xlsdata_web.dart` | The same functions through Dart FFI and WebAssembly |
| `lib/workbook.dart` | Workbook in the window. excel_plus reads it and calculates formulas; it never writes the file. |
| `tool/serve.py` | Local test server for the web version. No API keys and no isolation, so never make it public. |

`CMPL_HOME` is the folder that contains `bin/cmpl` and `Thirdparty`.

```sh
# desktop
flutter run -d macos --dart-define=CMPL_HOME=$CMPL_HOME

# browser, http://localhost:8123
tool/build_web.sh
CMPL_HOME=$CMPL_HOME python3 tool/serve.py

# tests; XLSDATA_DIR=<folder> also solves every .xdat project below that folder
CMPL_HOME=$CMPL_HOME flutter test
flutter test integration_test -d macos --dart-define=CMPL_HOME=$CMPL_HOME
```

The build needs CMake and fetches OpenXLSX at a fixed commit.

## Known limits

- The solver is always HiGHS; `%solver` lines are ignored.
- Cells with a formula cannot be overwritten, and formulas cannot be edited.
- The window shows values, bold text and column widths, but no colours, borders, merged cells or charts. They stay in the file.
- excel_plus rounds a few values differently from Excel (`ROUND` at exactly half a unit) and evaluates `SUMIF` with a `#REF!` criterion to `#REF!` instead of 0.
- OpenXLSX splits column definitions into single columns, which makes some files larger.
