# Cmpl Studio

Cmpl Studio (repository: CmplIde) is the IDE of [CMPL](https://github.com/MikeSteglich/Cmpl2) (Coliop|Coin Mathematical Programming Language) for macOS, Windows and Linux. It is written in Flutter and succeeds Coliop (Qt).

Cmpl Studio is a package of its own that contains CMPL and the solvers HiGHS and SCIP. CMPL for the command line and pyCMPL for Python are separate packages. All three are built by `Cmpl2/dist/buildDist.py`. A project of the Technical University of Applied Sciences Wildau.

## Features

- **Models and folders:** *Open* shows a model alone with the files that belong to it (named by `%data`, `%xlsdata` or `%include`, and the Excel file of an XlsData file), *Open folder* all models of the folder. The arrow before a model shows its files; the button beside the logo hides the list. *New model* needs no folder, the place is asked for when it is saved. A file comes to a model by its entry in the model (`%data`, `%xlsdata`, `%include`): if it is not in the folder, it is marked as missing in the list, and a click on it or solving the model offers to create or to load it. All files of a model belong into its folder; for one that uses files elsewhere the app offers to copy them, `cmpl` itself needs no such rule. *Save as* copies a model, on request with its files. *Delete* (menu File, right click or long press in the list) asks which files of a model go with it; those used by another model are not preselected. The desktop app moves them to the trash (on Linux with `gio`) and asks before it deletes for good, the browser has no trash.
- **CMPL bundle (`.cmplz`):** one file with the model and all its files, made by *Save as* and opened like a model. It is a ZIP file with the files unchanged, so any ZIP program can read it; `cmpl` and pyCmpl do not. The app works with a copy and writes the whole bundle when saving; if another program has changed it, it asks first. *Export* writes the current file or all files, *Replace current file* takes one back, for example after a change in Excel. A double click on a bundle or a model opens Cmpl Studio. On Windows and Linux the app registers itself for that at its first start, for the current user only; a copy registered before stays as long as it exists. A program the user has chosen in Windows for these files stays, too; the app then says once how to change it.
- **Editor** for CMPL models and CmplData with syntax highlighting, suggestions for names from the model and its data, find and replace.
- **CmplData as table:** sets and parameters can be changed as table or as text. A change in the table touches only the places concerned, comments and layout stay. A new, removed or renamed element of a set is carried over to the parameters over this set. Ranges copied in Excel can be pasted.
- **XlsData and Excel:** the sets, parameters and outputs of an XlsData file at the left, the Excel file at the right, with formulas in the language of the app. Solving uses the cells as they are in the window and enters the solution there. The cells of an element are chosen by dragging over them in the sheet; the Excel file is changed only by saving. Excel itself is not needed.
- **Solving** (F5), **checking** (F7) and **cancelling** (F6). Unsaved changes are used without saving the files. Cancelling stops cmpl with all its child processes.
- **Zooming** the whole window with Cmd/Ctrl and +, - or 0 (original size).
- **Light or dark**, as the system or fixed, and the files and projects opened last (menu File, start page).
- **Computing on a CMPL server**: the desktop app solves on the own computer or, if chosen in the settings, on a CMPL server with its address and an API key. Only the model and its data are sent, never an Excel file.
- **Web version**: the same app in the browser, delivered by the CMPL server. *Open* asks for a CMPL bundle or single files, or for a folder: a page cannot read the neighbours of a chosen file. Bundles, files, folders and `.zip` files can also be dragged into the window. In Chrome and Edge it saves into the opened files or the opened folder, in Safari and Firefox saving downloads the changed file or the whole bundle, *Save all* a bundle, and new models become bundles; all browsers also keep the files in their storage. It asks once for the API key. It always computes on the server it comes from. A link at the bottom leads to the source code, two more to the legal notice and the privacy policy if the server has these pages: templates and guide in [`legal/`](legal/README.md).
- **Nonlinear models** with SCIP, if it is part of the CMPL runtime, or with Gurobi from version 14 on.
- **More solvers** installed on the computer (CBC, GLPK, CPLEX, Gurobi): found, chosen and tested in the settings, their paths are in `~/.cmpl3/solvers`.
- **Results:** objective and statistics, solution as table, list of variables and constraints, messages with a jump to the line, live output of cmpl and the solver.
- **Short help** (F1): fourteen topics with search, shown for the word of CMPL at the cursor or the kind of the current file. The menu also opens the manual of CMPL in the browser: the desktop app takes it from `doc/` of the CMPL runtime, the web version from its server (`cmpl-manual.html` beside the app, put there by `setupServer.sh`).
- German, English, French, Italian and Spanish. The language can be changed at any time with the button in the toolbar and on the start page. The language of the system is chosen at the first start; XlsData shows and reads formulas, numbers and error values as Excel does in the chosen language.

`.xlsm` files and creating new Excel files are not supported. The window shows fonts, colours, borders, number formats, alignment, column widths, row heights and merged cells of a workbook, but no charts, pictures, conditional formatting or table styles; they stay in the file.

## Structure

| Folder | Content |
|---|---|
| `lib/model` | reader for CmplData with changes to the text, files of a model, results of cmpl |
| `lib/backend` | computing, files and other programs: interfaces, and their local implementation (`*_io.dart`) |
| `lib/xls` | Excel files: excel_plus reads them and calculates formulas, the library in `native` writes them |
| `native` | build of the C++ library for XlsData (cell ranges, CmplData, cells of the solution) and for writing `.xlsx` files with OpenXLSX. Its source is part of cmpl, `src/XlsData` in Cmpl2, and is fetched at a fixed commit |
| `lib/ui` | user interface |
| `assets/i18n` | texts, one file per language. A new language also needs an entry in `lib/i18n/strings.dart` and the names of the Excel functions in `lib/xls`; `test/i18n_test.dart` checks that the files are complete |
| `assets/help` | short help, one file per language with the same topics in the same order; the format is described in `lib/model/help_text.dart`, `test/help_test.dart` compares the languages and solves the models |
| `assets/icon` | app icon: sources (SVG) and the picture shown in the app |

## Running CMPL

Cmpl Studio starts the program `cmpl` directly, without Python: `cmpl <model> -data-stdin <model> -cmsg 1 -solution 1`. The model goes over stdin, messages and solution come as JSON over stdout. Changed data files that are not saved yet are passed as temporary files with `-filealias`, and so are the values of an XlsData file, as CmplData: `%xlsdata` is replaced by `%data` in the text for cmpl. Only HiGHS leaves a file in the project folder (`Highs.log`).

The runtime (a folder with `bin/cmpl`) is searched in this order, see `lib/backend/backend_local_io.dart`:

1. environment variable `CMPL_STUDIO_HOME`, for the development
2. macOS: `Cmpl Studio.app/Contents/Resources/cmpl/`
3. beside the app as in the package of Cmpl Studio

## Development

Requirements: Flutter (Dart SDK ^3.12) and CMake; the first build fetches the XlsData library of cmpl and OpenXLSX at fixed commits. Platform toolchains:
- macOS: Xcode
- Windows: Visual Studio with the C++ workload
- Linux: GTK 3 development packages, clang, cmake, ninja

```bash
flutter pub get
flutter run -d macos                       # or windows / linux
flutter analyze
flutter test
flutter build macos --release              # or windows / linux
```

To solve during development, set `CMPL_STUDIO_HOME` to a CMPL runtime. The tests with cmpl run only if `CMPLHOME` is set (with a slash at the end):

```bash
CMPLHOME=/path/to/cmpl/ flutter test
```

`CDAT_FILES=folder:folder` compares further data files with the reader of cmpl, `PROJECTS=folder:folder` opens and solves existing projects (as copies), `SHOTS=folder` writes pictures of the window.

## Distribution

The package of Cmpl Studio is built in the Cmpl2 repository, on each target system:

```bash
cd ../Cmpl2
python3 dist/buildDist.py                  # Cmpl Studio, and CMPL for the command line
python3 dist/buildDist.py --ide-bundle "../CmplIde/build/macos/Build/Products/Release/Cmpl Studio.app"   # already built IDE
```

`buildDist.py` runs `flutter build <os> --release` in `../CmplIde` (`--ide-src`). Then it puts the IDE together with the runtime:
- **Linux** (`.zip`): the program is `CmplStudio/Cmpl Studio`, CMPL is in the folder `cmpl` beside it.
- **Windows** (`.zip`): Flutter needs its DLLs beside the program, so the IDE, the VC++ runtime DLLs and CMPL go to `CmplStudio/app/`. `CmplStudio/Cmpl Studio.exe` is a small program that starts it (`windows/starter`).
- **macOS** (`.dmg`): the runtime is embedded into the app and the app is signed again. With `--sign` / `--notarize` this uses a Developer ID and notarizes, see `Cmpl2/dist/README.md`.

The Xcode build phase **Bundle CMPL Runtime** (Release only) calls the bundler `$CMPL_BUNDLER` (default `../../pyCmplBin/bundleCmplIntoApp.sh`). If it does not exist, the phase only prints a warning. `buildDist.py` sets `CMPL_BUNDLER` to a path that does not exist and embeds the runtime itself.

### Builds on GitHub

Web version (result in `build/web`, to be delivered at `/` of the address whose `/v1/` is the CMPL server):

```bash
tool/buildWeb.sh
```

`web/xlsdata.js` and `web/xlsdata.wasm` are the library for Excel data as WebAssembly. `.github/workflows/web.yml` builds and commits them for a push with `[build wasm]` in the commit message, and builds the web version with `[build web]`.

`.github/workflows/desktop.yml` builds and tests Cmpl Studio, CMPL for the command line and the wheel of pyCMPL for Windows, Linux and macOS (Apple silicon and Intel) with the branch DevCmpl3 of Cmpl2 and devCmpl3 of pyCmpl. A push builds only the systems named in the commit message, e.g. `[build linux]` or `[build macos macos-intel]`; by hand it is started under Actions. Each package is attached to the run as a file of its own, the pictures of the tests as `Pictures-<system>`.

The macOS app comes as a `.dmg` to drag it to Applications, CMPL as a `.zip`. With these secrets of the repository (the same as in LogisticsLabApp) both are signed with a Developer ID and notarized by Apple, without them the app is signed ad hoc and macOS blocks it after a download:

| Secret | |
|---|---|
| `MACOS_CERTIFICATE`, `MACOS_CERTIFICATE_PASSWORD` | certificate "Developer ID Application" with its private key as `.p12`, base64, and its password |
| `MACOS_SIGN_IDENTITY` | `Developer ID Application: <name> (<team id>)` |
| `NOTARY_KEY`, `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID` | API key of App Store Connect (`AuthKey_….p8`, base64), its key id and issuer id |

### Releases

All packages are in the folder `/download/` of the website. The website and `pip` take the newest version from the names of the files: the one of Cmpl Studio is in `pubspec.yaml`, the one of CMPL in `src/Control/MainControl.hh` of Cmpl2.

1. Build all four systems with "Desktop builds" and test the packages.
2. `tool/fetchPackages.py --run <numbers of the runs> --check` checks whether all twelve packages are there.
3. `tool/fetchPackages.py --run <numbers of the runs> --to root@server:/var/www/cmplserver_site/download/` publishes them (another user of the server: with `--sudo`). Older versions may stay there. With a folder of your own computer after `--to` it only downloads them.

## macOS permissions

- **Excel:** neither Cmpl Studio nor `cmpl` (branch DevCmpl3) needs Excel for `%xlsdata`. An older `cmpl` started in a terminal reads it via xlwings, which controls Microsoft Excel with Apple Events.
- **Sandbox:** the app is not sandboxed (`com.apple.security.app-sandbox` = false), because it starts cmpl and the solvers as external processes.

## License

© 2026 Mike Steglich, Technical University of Applied Sciences Wildau, Germany

Cmpl Studio is free software under the [GNU Affero General Public License v3](LICENSE) or any later version (AGPL-3.0-or-later). Anyone who offers a modified version as a network service, for example as a web app, must make the source code of the changes available to its users.

CMPL, whose XlsData library is part of the app, is licensed under the GPL v3. Flutter, the Dart packages from `pubspec.yaml` and OpenXLSX have their own licenses.
