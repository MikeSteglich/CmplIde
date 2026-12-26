# Cmpl Studio

Cmpl Studio (repository: CmplIde) is the IDE of [CMPL](https://github.com/MikeSteglich/Cmpl2) (Coliop|Coin Mathematical Programming Language) for macOS, Windows and Linux. It is written in Flutter and succeeds Coliop (Qt).

Cmpl Studio is part of the CMPL distribution, which is built by `Cmpl2/dist/buildDist.py`. A project of the Technical University of Applied Sciences Wildau.

## Features

- **Projects:** a project is a folder. The files at the left are ordered by model, each with its data and included files (`%data`, `%include`).
- **Editor** for CMPL models and CmplData with syntax highlighting, suggestions for names from the model and its data, find and replace.
- **CmplData as table:** sets and parameters can be changed as table or as text. A change in the table touches only the places concerned, comments and layout stay. A new, removed or renamed element of a set is carried over to the parameters over this set. Ranges copied in Excel can be pasted.
- **Solving** (F5), **checking** (F7) and **cancelling** (F6). Unsaved changes are used without saving the files. Cancelling stops cmpl with all its child processes.
- **Zooming** the whole window with Cmd/Ctrl and +, - or 0 (original size).
- **Nonlinear models** with SCIP, if it is part of the CMPL runtime.
- **Results:** solution as table, list of variables and constraints, messages with a jump to the line, live output of cmpl and the solver.
- German and English.

XlsData (`.xdat`) can be edited as text only for now, models with `%xlsdata` cannot be solved yet.

## Structure

| Folder | Content |
|---|---|
| `lib/model` | reader for CmplData with changes to the text, files of a model, results of cmpl |
| `lib/backend` | computing, files and other programs: interfaces, and their local implementation (`*_io.dart`) |
| `lib/ui` | user interface |
| `assets/i18n` | texts in German and English |

## Running CMPL

Cmpl Studio starts the program `cmpl` directly, without Python: `cmpl <model> -data-stdin <model> -cmsg 1 -solution 1`. The model goes over stdin, messages and solution come as XML over stdout. Changed data files that are not saved yet are passed as temporary files with `-filealias`. Only HiGHS leaves a file in the project folder (`Highs.log`).

The runtime (a folder with `bin/cmpl`) is searched in this order, see `lib/backend/backend_local_io.dart`:

1. environment variable `CMPL_STUDIO_HOME`, for the development
2. macOS: `Cmpl Studio.app/Contents/Resources/cmpl/`
3. beside the app as in the CMPL distribution

## Development

Requirements: Flutter (Dart SDK ^3.12). Platform toolchains:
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

The CMPL distribution with Cmpl Studio is built in the Cmpl2 repository, on each target system:

```bash
cd ../Cmpl2
python3 dist/buildDist.py                  # cmpl, HiGHS, cmplStarter, cmplServer and Cmpl Studio
python3 dist/buildDist.py --ide-bundle "../CmplIde/build/macos/Build/Products/Release/Cmpl Studio.app"   # already built IDE
```

`buildDist.py` runs `flutter build <os> --release` in `../CmplIde` (`--ide-src`). Then it puts the IDE together with the runtime:
- **Windows, Linux:** the IDE goes to `Cmpl2/Cmpl Studio/`, and its program `cmpl_ide[.exe]` is renamed to `Cmpl Studio[.exe]`. On Windows the VC++ runtime DLLs are added.
- **macOS:** the runtime is embedded into the app and the app is signed again. With `--sign` / `--notarize` this uses a Developer ID and notarizes, see `Cmpl2/dist/README.md`.

The Xcode build phase **Bundle CMPL Runtime** (Release only) calls the bundler `$CMPL_BUNDLER` (default `../../pyCmplBin/bundleCmplIntoApp.sh`). If it does not exist, the phase only prints a warning. `buildDist.py` sets `CMPL_BUNDLER` to a path that does not exist and embeds the runtime itself.

## macOS permissions

- **Excel:** CMPL reads Excel data (`%xlsdata`, CmplXlsData) via xlwings, which controls Microsoft Excel with Apple Events. For this the app has `NSAppleEventsUsageDescription` in `Info.plist` and the entitlement `com.apple.security.automation.apple-events`. On first use macOS asks whether Cmpl Studio may control Excel. The permission can be changed in System Settings → Privacy & Security → Automation and reset with `tccutil reset AppleEvents org.coliop.cmplIde`.
- **Sandbox:** the app is not sandboxed (`com.apple.security.app-sandbox` = false), because it starts cmpl and the solvers as external processes.

## Authors

Mike Steglich - Technical University of Applied Sciences Wildau, Germany
