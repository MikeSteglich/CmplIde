# Cmpl Studio

Cmpl Studio (repository: CmplIde) is the IDE of [CMPL](https://github.com/MikeSteglich/Cmpl2) (Coliop|Coin Mathematical Programming Language) for macOS, Windows and Linux. It is written in Flutter and succeeds Coliop (Qt).

Cmpl Studio is part of the CMPL distribution, which is built by `Cmpl2/dist/buildDist.py`. A project of the Technical University of Applied Sciences Wildau.

## Features

- **Editor** for CMPL models (`.cmpl`) with syntax highlighting, undo/redo, zoom and go to line.
- **Data files:** the files of a problem from the `%data` / `%xlsdata` header entries (`.cdat`, `.xdat`) appear in a file list and can be edited next to the model.
- **Tabs:**
  - **Problem:** editor and the CMPL messages. A click on a message jumps to its line.
  - **Output:** live output of cmpl and the solver.
  - **Solution:** the solution report.
- **Solving** (F5) and **cancelling** (F6). Cancelling also stops the solver started by cmpl.
- **CmplServer:** solving on a server works through the CMPL options in the model (`-url`, `-send`, `-knock`, `-retrieve`). Cmpl Studio has no own server action.
- **Print / PDF** of the model.
- **CmplShell** (macOS, Windows) and the **CMPL manual** from the Help menu.
- **Settings** in `~/.cmpl`: last working directory and font size, in the same format as Coliop.

## Running CMPL

Cmpl Studio starts the `cmpl` script of the CMPL runtime with `-solutionAscii -cmsg`. It then reads the `.cmsg` message file and the `.sol` solution file next to the model. Where it looks for the runtime is defined in `lib/services/cmpl_paths.dart`:

| System | CMPL runtime |
|---|---|
| macOS | inside the app: `Cmpl Studio.app/Contents/Resources/cmpl/` (`cmpl`, `bin/`, `Thirdparty/Highs/` …) |
| macOS, fallback | the directory four levels above `Contents/MacOS/`, i.e. next to the folder containing the app (old Coliop layout) |
| Windows | `cmpl.bat` in the directory above `Cmpl Studio.exe` |
| Linux | `cmpl` in the directory above `Cmpl Studio` |

On macOS the runtime is inside the app, so that it is complete after App Translocation (start from the Downloads folder).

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

To solve during development, Cmpl Studio needs a CMPL runtime at the place from the table above. The simplest way is a complete distribution build.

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
