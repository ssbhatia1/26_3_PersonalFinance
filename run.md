# Personal Finance App — Run Guide

**Project:** Personal Finance Management System  
**Package:** `personal_finance`  
**Version:** `1.0.0+1`  
**Framework:** Flutter  
**State management:** Riverpod  
**Database:** Local SQLite  
**Document purpose:** Instructions for installing dependencies, validating, running, and building the application on a developer machine.

> This guide is based on the repository files inspected at the time of writing. Confirm the installed Flutter/Dart versions and platform toolchains before running commands. Do not treat every platform listed in the feature document as verified runtime support.

---

## 1. Project prerequisites

Install and configure the following:

| Requirement                                                       | Purpose                                                          |
| ----------------------------------------------------------------- | ---------------------------------------------------------------- |
| Git                                                               | Clone and manage the source repository                           |
| Flutter SDK                                                       | Build and run the application                                    |
| Dart SDK                                                          | Included with Flutter; must satisfy the project's SDK constraint |
| Android Studio + Android SDK                                      | Required for Android emulator/device builds                      |
| Visual Studio 2022 with **Desktop development with C++** workload | Required for Windows desktop builds                              |
| VS Code or Android Studio                                         | Recommended IDE                                                  |

### SDK compatibility

The `pubspec.yaml` file specifies:

```yaml
environment:
  sdk: ^3.12.2
```

Use a Flutter installation whose bundled Dart SDK satisfies this constraint. Check the installed versions:

```powershell
flutter --version
dart --version
flutter doctor -v
```

Resolve the relevant `flutter doctor` issues for the platform you intend to run. A missing Visual Studio installation prevents Windows desktop builds; it does not by itself prevent Android builds.

---

## 2. Get the project

If the repository has not been cloned yet:

```powershell
git clone https://github.com/ssbhatia1/26_3_PersonalFinance.git
cd 26_3_PersonalFinance
```

If the project is already present locally, open PowerShell in its root directory instead.

Check the current branch and working tree:

```powershell
git branch
git status
```

Do not overwrite or discard local work when switching branches.

---

## 3. Install Flutter dependencies

From the directory containing `pubspec.yaml`, run:

```powershell
flutter pub get
```

If dependency resolution fails, first check the Flutter/Dart versions and read the complete error. Do not run a major dependency upgrade as an automatic fix.

---

## 4. Validate the project

Run static analysis:

```powershell
flutter analyze
```

Run the automated tests:

```powershell
flutter test
```

The repository includes a widget smoke test at `test/widget_test.dart`. A passing smoke test is useful but does not prove that every feature works end-to-end.

---

## 5. Run the application

### Option A — Windows desktop

Prerequisite: Visual Studio 2022 with the **Desktop development with C++** workload, including the Windows desktop build tools.

Check available devices:

```powershell
flutter devices
```

Run:

```powershell
flutter run -d windows
```

### Option B — Android emulator or physical device

1. Install Android Studio and the Android SDK.
2. Create and start an Android emulator, or connect an Android device with USB debugging enabled.
3. Check that Flutter detects it:

```powershell
flutter devices
```

4. Run the app using the device identifier shown by that command:

```powershell
flutter run -d <device-id>
```

Replace `<device-id>` with the actual identifier. Do not type the angle brackets.

### Web target — not verified

The feature directory describes mobile, desktop, tablet, and web. However, the inspected database implementation imports `dart:io` and initializes SQLite through `sqflite_common_ffi`; the current code therefore does not establish working Flutter Web support. Do not use Chrome as the primary run target until web compatibility has been reviewed and tested.

---

## 6. Database and local data

The application initializes its database before calling `runApp()` in `lib/main.dart`.

The database implementation is in:

- `lib/core/database/app_database.dart`
- `lib/core/database/database_tables.dart`
- `lib/core/database/seed_data.dart`

The inspected database code uses SQLite, enables foreign-key constraints, and configures `sqflite_common_ffi` for Windows, Linux, and macOS desktop platforms.

**Important data-safety notes:**

- Treat the local SQLite database as user data.
- Do not delete application data or database files as a routine troubleshooting step.
- Do not reset the database unless the developer explicitly intends to erase local records and has made a backup.
- The exact database file location should be confirmed from the runtime path printed by the app (`Opening SQLite database at: ...`) and the path logic in `app_database.dart`.

---

## 7. Useful development commands

```powershell
# Show Flutter and Dart versions
flutter --version
dart --version

# Check toolchain and connected devices
flutter doctor -v
flutter devices

# Resolve packages
flutter pub get

# Static analysis
flutter analyze

# Run tests
flutter test

# Run on Windows desktop
flutter run -d windows

# Run on a detected device
flutter run -d <device-id>

# Build Windows release (requires Windows desktop toolchain)
flutter build windows --release

# Build Android APK (requires Android toolchain)
flutter build apk --release
```

---

## 8. Troubleshooting

### `flutter` or `dart` is not recognized

- Confirm Flutter SDK is installed.
- Add the Flutter SDK's `bin` directory to the Windows `PATH`.
- Close and reopen PowerShell.
- Re-run `flutter --version` and `dart --version`.

### Dart SDK constraint or dependency resolution error

- Compare the installed Dart version with the constraint in `pubspec.yaml`.
- Install a compatible Flutter SDK version.
- Re-run `flutter pub get`.
- Do not edit package constraints or upgrade dependencies without reviewing compatibility.

### Windows build tools missing

- Install Visual Studio 2022.
- Select **Desktop development with C++** in the Visual Studio Installer.
- Re-run `flutter doctor -v`.

### No Android device detected

- Start an Android emulator in Android Studio, or connect a device with USB debugging enabled.
- Accept the device authorization prompt.
- Run `flutter devices` again.

### SQLite or database initialization error

- Capture the full terminal error and stack trace.
- Confirm the selected platform is supported by the current database implementation.
- Do not delete the database or modify schema code before identifying the cause.

---

## 9. Repository entry points

| Area                        | Path                     |
| --------------------------- | ------------------------ |
| Application entry point     | `lib/main.dart`          |
| Theme and design constants  | `lib/core/constants/`    |
| SQLite implementation       | `lib/core/database/`     |
| Data models                 | `lib/data/models/`       |
| Data repositories           | `lib/data/repositories/` |
| Riverpod providers          | `lib/providers/`         |
| Feature screens             | `lib/ui/`                |
| Automated tests             | `test/`                  |
| Package and SDK constraints | `pubspec.yaml`           |

For the product's planned feature inventory, see `features.md`. For product requirements, see `prd.md`.

---

## 10. First-run checklist

- [ ] Flutter and Dart versions satisfy `pubspec.yaml`.
- [ ] `flutter doctor -v` has no blocking issue for the selected target.
- [ ] The project is opened from its root directory.
- [ ] `flutter pub get` completes successfully.
- [ ] `flutter analyze` has been reviewed.
- [ ] `flutter test` has been run and results recorded.
- [ ] The app starts on a supported target.
- [ ] Database initialization completes without errors.
- [ ] Local data is backed up before any destructive database operation.

run the fluter application 26_3_PersonalFinance\frontend> flutter run -d web-server --web-hostname 127.0.0.1 --web-port 5173

---

## 11. Known verification limits

This document records commands and setup steps supported by the inspected repository structure. It does **not** claim that the application has already been successfully built or run on the current machine. Runtime success must be confirmed by executing the commands and recording their actual output.

In particular:

- The required Dart SDK is `^3.12.2`; the machine's installed version must be checked.
- Windows desktop requires the Windows C++ build toolchain.
- Flutter Web compatibility is not established by the inspected SQLite implementation.
- The feature list is a product/feature description, not proof that every listed capability has passed functional testing.
