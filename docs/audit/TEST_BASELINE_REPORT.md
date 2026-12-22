# Test Baseline Report

## Toolchain

| Check | Result |
|---|---|
| Flutter SDK | Installed at `C:\Users\trupt\Downloads\flutter\bin\flutter.bat` |
| Dart SDK | Installed at `C:\Users\trupt\Downloads\flutter\bin\dart.bat` |
| Maven | Installed at `C:\Users\trupt\Downloads\apache-maven-3.9.16-bin\apache-maven-3.9.16\bin\mvn.cmd` |
| `flutter pub get` | Succeeded |
| `dart analyze --fatal-warnings` | Failed: 11 warnings, exit status 2 |
| Backend `mvn test` | Passed: 3 tests, 0 failures/errors |

## Flutter Static Analysis

Eleven warnings were reported, including:

- unused `_uuid` field
- dead/null-aware code in PDF export
- unused imports
- unused splash animation fields

## Flutter Test Inventory

- 20 test files.
- 124 declared `test()`/`testWidgets()` cases.
- Tests cover accounting, adjustments, accounts, attachments, auth, budgets, backup/export, goals, investments, models, reports, recurring transactions, tutorial, and widgets.

## Flutter Execution Baseline

The full suite was started and monitored. At 36 seconds, before the run was stopped, the expanded reporter showed:

- 111 tests passed.
- 10 tests failed.
- One or more tests were still running.

The failures observed included:

- Dashboard text/layout assertions not found.
- Report chart/empty-state text not found.
- Report monthly trend and category trend value mismatches.
- ReportsScreen compact and tab-layout assertions.
- Tutorial sign-in transition not reaching `ResponsiveScaffold`.

Additional runtime warnings included:

- `InvestmentNotifier.loadInvestments` using a disposed Riverpod ref.
- `cleanUntokenizedData()` executing against an in-memory database before the transactions table existed.

This is a baseline, not a certified pass/fail count, because the suite was stopped and no final machine-readable summary was retained.

## CI and Coverage

- `.github/workflows/validate.yml` runs frontend static analysis but not `flutter test`.
- No coverage report is present.
- No performance benchmark is present.
- No migration test matrix is present.
- No end-to-end test runner is configured.

## Immediate Test Priorities

1. Resolve or rewrite stale UI test expectations.
2. Fix Riverpod disposed-ref lifecycle behavior.
3. Add foreign-key behavior to in-memory test setup.
4. Add backup restore round-trip tests for all entity types.
5. Add monetary edge-case tests at cent/decimal boundaries.
6. Add migration tests from database versions 1–8 to 9.
7. Add multi-user isolation tests.
8. Add Flutter tests to CI and gate releases on a complete pass.
