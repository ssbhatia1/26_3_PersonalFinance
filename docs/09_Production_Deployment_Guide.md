# 09 - Production Deployment Guide

| Metadata | Details |
|---|---|
| **Document ID** | DEP-009 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Based on Repository & CI Inspection) |
| **Review Status** | Pending Release Engineering Review |
| **Deployment Verification Status** | `NEEDS VERIFICATION` (No verified production build/release output in this environment) |

---

## 1. Deployment Overview

`personal_finance` (`1.0.0+1`) is a client-only local-first Flutter application. There is **no backend server, cloud database, or API infrastructure** to provision or deploy in the current release scope.

Deployment consists of compiling and packaging platform-specific client installers/archives from the Flutter project.

---

## 2. Supported Platforms & Compatibility Matrix

| Platform | Runner Folder | CI Packaging Job (`.github/workflows/release.yml`) | Database Adapter Readiness | Deployment Status |
|---|---|---|---|---|
| **Windows (x64)** | `windows/` | `build-windows` (`.exe` via Inno Setup + portable `.zip`) | `sqflite_common_ffi` + portable/Documents path | `NEEDS VERIFICATION` |
| **Linux (x64)** | `linux/` | `build-linux` (`.deb` via `build_deb.sh` + `.zip`/`.tar.gz`) | `sqflite_common_ffi` + portable/Documents path | `NEEDS VERIFICATION` |
| **macOS** | `macos/` | `build-macos` (`.dmg` & `.zip` via `build_dmg.sh`) | `sqflite_common_ffi` + portable/Documents path | `NEEDS VERIFICATION` |
| **Android** | `android/` | `build-android` (`.apk` using Java 21) | `sqflite` native SQLite | `NEEDS VERIFICATION` (Signed with debug key in `build.gradle.kts`) |
| **iOS** | `ios/` | `build-ios` (`--no-codesign` `.ipa`) | `sqflite` native SQLite | `NEEDS VERIFICATION` (Unsigned CI build only) |
| **Web** | `web/` | Not configured in `release.yml` | Incompatible (`AppDatabase` imports `dart:io` and uses `sqflite_common_ffi`) | `NOT IMPLEMENTED` |

---

## 3. Required SDKs & Toolchain

| Requirement | Version / Constraint | Purpose |
|---|---|---|
| Flutter SDK | Stable channel bundling Dart `^3.12.2` | Build and test execution |
| Dart SDK | `^3.12.2` (`pubspec.yaml`) | Language runtime |
| Git | Latest | Source checkout |
| Windows Toolchain | Visual Studio 2022 (`Desktop development with C++`) + Inno Setup 6 (`ISCC.exe`) | Windows desktop binary & `.exe` installer |
| Linux Toolchain | `ninja-build`, `libgtk-3-0`, `libgtk-3-dev`, `dpkg-deb`, `zip` | Linux binary & `.deb` package |
| macOS / iOS Toolchain | Xcode + `hdiutil` + `ditto` + Apple signing certs (for signed distribution) | macOS `.dmg`/`.zip` & iOS `.ipa` |
| Android Toolchain | Java 21 (`temurin`), Android SDK, release keystore | Android `.apk` / `.aab` |

---

## 4. Environment Setup & Pre-Build Validation

Run from repository root:

```powershell
flutter --version
dart --version
flutter doctor -v
flutter pub get
dart analyze --fatal-warnings
flutter test
```

> [!IMPORTANT]
> In `.github/workflows/validate.yml`, CI currently runs only on `workflow_dispatch` and executes `dart analyze --fatal-warnings` without running `flutter test`. Run `flutter test` manually prior to any release build.

---

## 5. Platform Build & Packaging Commands

### 5.1 Windows (x64)

```powershell
flutter config --enable-windows-desktop
flutter build windows --release --build-name 1.0.0 --build-number 1
```
- **Installer (`.exe`)**: Compiled using `windows/installer/setup.iss` (`Inno Setup 6`). Installs to `{autopf}\Personal Finance` and explicitly excludes `*.db`, `*.sqlite*`, `.portable`, and `portable.txt` (`setup.iss` L51).
- **Portable Archive (`.zip`)**: `.github/workflows/release.yml` creates a `.portable` marker file and `data/` directory inside `build/windows/x64/runner/Release/` so `AppDatabase` stores `personal_finance_app.db` inside `data/`.

### 5.2 Linux (x64)

```bash
flutter config --enable-linux-desktop
flutter build linux --release --build-name 1.0.0 --build-number 1
chmod +x linux/packaging/build_deb.sh
./linux/packaging/build_deb.sh 1.0.0 build/dist 26_3_PersonalFinance
```
- Produces `26_3_PersonalFinance-Linux-x64.deb` (`Depends: libc6, libgtk-3-0`) and desktop bundle archives.

### 5.3 macOS

```bash
flutter config --enable-macos-desktop
flutter build macos --release --build-name 1.0.0 --build-number 1
chmod +x macos/packaging/build_dmg.sh
./macos/packaging/build_dmg.sh 1.0.0 build/dist 26_3_PersonalFinance
```
- Produces `26_3_PersonalFinance-macOS.dmg` and `26_3_PersonalFinance-macOS.zip`. Apple Developer signing/notarization is not configured in the workflow.

### 5.4 Android

```bash
flutter build apk --release --build-name 1.0.0 --build-number 1
```
- **Critical Configuration Gap**: `android/app/build.gradle.kts` L29–L33 currently sets `signingConfig = signingConfigs.getByName("debug")` on the `release` build type and retains the placeholder `TODO` comment. A production release key must be configured before Play Store / production distribution.

### 5.5 iOS

```bash
flutter build ios --release --no-codesign --build-name 1.0.0 --build-number 1
```
- CI packages an unsigned `.ipa` payload; valid Apple provisioning profiles and signing certificates are required for device/App Store deployment.

---

## 6. Deployment Limitations & Pre-Release Blockers

1. **No Verified Release Build**: Repository inspection shows workflow definitions (`release.yml`), not verified build/runtime logs from all 5 targets.
2. **Android Debug Signing**: `android/app/build.gradle.kts` signs release builds with debug keys.
3. **iOS / macOS Code Signing**: Not configured in `release.yml`.
4. **Security & Isolation Remediation**: Before general multi-user or production distribution, address findings `SEC-P1-01` through `SEC-P1-05` and `AUD-07` through `AUD-14`.
5. **Web Target Unsupported**: Do not ship `web/` until `AppDatabase` supports a Web SQLite/IndexedDB adapter.

---

## 7. Production Release Checklist

- [ ] `flutter pub get` succeeds cleanly.
- [ ] `dart analyze --fatal-warnings` passes with 0 errors/warnings.
- [ ] All 124 tests in `flutter test` pass (and FK enforcement tested).
- [ ] Android release signing keystore configured (replacing debug signing).
- [ ] Desktop installers (`.exe`, `.deb`, `.dmg`) and mobile artifacts smoke-tested on target OSes.
- [ ] Demo user seeding (`_ensureDemoUser`) and destructive startup cleanup (`cleanUntokenizedData`) reviewed/disabled for production safety.
- [ ] Security disclosures and backup encryption requirements reviewed and signed off.

---

## 8. Related Documents

- [08 - Test Execution & Performance Report](08_Test_Execution_Performance_Report.md)
- [10 - Backup, Recovery & Rollback Guide](10_Backup_Recovery_Rollback_Guide.md)
- [12 - Release Notes](12_Release_Notes.md)
