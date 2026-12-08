# Git Branching Strategy & Repository Workflow

| Metadata | Details |
|---|---|
| **Document ID** | GIT-003 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Repository** | `https://github.com/ssbhatia1/26_3_PersonalFinance.git` |
| **Current Checked-Out Branch** | `trupti` (`HEAD -> trupti` at commit `18dd7fc`) |
| **Primary Remote Branch** | `master` / `origin/master` (at commit `c1fa16a`) |
| **Existing Git Tags** | `v1.0.0` (at commit `9740019`) |
| **Visual Diagrams** | [GIT_BRANCHING_WORKFLOW.mmd](diagrams/GIT_BRANCHING_WORKFLOW.mmd) · [GIT_BRANCHING_WORKFLOW.svg](diagrams/GIT_BRANCHING_WORKFLOW.svg) |

---

## 1. Inspected Git State (Verified Facts)

Running `git branch -a`, `git remote -v`, `git tag -l`, and `git log --graph --oneline` in the repository confirms:

| Git Element | Verified Name / Value | Status | Notes |
|---|---|---|---|
| **Current Local Branch** | `trupti` | **Existing (Active)** | Points to `18dd7fc` (`docs: add project run guide and repository analysis`), 1 commit ahead of `master`, plus local documentation additions. |
| **Primary / Stable Branch** | `master` & `remotes/origin/master` | **Existing** | Points to `c1fa16a` (`feat: add SettingsRepository for data export, import, and backup functionality`). |
| **`main` Branch** | — | **Does Not Exist** | Repository uses `master` instead of `main`. |
| **Development Branch** | — | **Does Not Exist** | No shared `develop` or `dev` branch exists; `trupti` is a personal/contributor branch. |
| **Feature / Bugfix Branches** | — | **Do Not Exist** | No `feature/*` or `fix/*` branches exist in local or remote refs. |
| **Release / Hotfix Branches** | — | **Do Not Exist** | Release automation triggers on `v*` tags or GitHub Releases (`.github/workflows/release.yml`). |
| **Tags** | `v1.0.0` | **Existing** | Points to initial commit `9740019`. |

### Current Repository Gaps

1. **Personal Contributor Branching**: Work is currently accumulated on a contributor-named branch (`trupti`) rather than scoped `feature/*` or `docs/*` branches.
2. **No Integration Branch**: There is no `develop` branch isolating in-progress work from stable `master`.
3. **Manual-Only CI Validation**: `.github/workflows/validate.yml` only triggers on `workflow_dispatch` (manual click) and runs `dart analyze --fatal-warnings`—it does **not** run automatically on Pull Requests and does **not** execute `flutter test`.

---

## 2. Visual Git Branching & Workflow Diagram

![Git Branching Workflow Diagram](diagrams/GIT_BRANCHING_WORKFLOW.svg)

```mermaid
flowchart LR
    classDef stable fill:#ECFDF5,stroke:#10B981,stroke-width:2px,color:#065F46
    classDef current fill:#EFF6FF,stroke:#2563EB,stroke-width:2px,color:#1E3A8A
    classDef proposed fill:#F8FAFC,stroke:#64748B,stroke-dasharray:5 5,color:#334155
    classDef gate fill:#FFF7ED,stroke:#EA580C,stroke-width:1.5px,color:#9A3412
    classDef qa fill:#F5F3FF,stroke:#7C3AED,stroke-width:1.5px,color:#4C1D95

    Master["master / origin/master (Stable)"]:::stable
    Trupti["trupti (Current Branch @ 18dd7fc)"]:::current
    Dev["develop [PROPOSED]"]:::proposed
    Feat["feature/* & fix/* [PROPOSED]"]:::proposed
    PR["Pull Request + Review + CI [PROPOSED]"]:::qa
    Rel["release/vX.Y.Z [PROPOSED]"]:::proposed
    Tag["Tag vX.Y.Z -> release.yml"]:::gate

    Master --> Trupti
    Trupti -.->|"PR Merge"| Dev
    Dev --> Feat
    Feat --> PR
    PR --> Dev
    Dev --> Rel
    Rel -->|"QA + Merge"| Master
    Master --> Tag
```

---

## 3. Recommended Team Branching Strategy

To support multi-developer collaboration, safe code review, and clean releases while preserving `master` as the stable trunk:

| Branch Pattern | Existence | Purpose & Lifetime | Base Branch | Merges Into |
|---|---|---|---|---|
| `master` | **Existing** | Protected production-ready stable trunk. Tagged for releases (`v*`). | — | — |
| `trupti` | **Existing (Current)** | Active contributor working branch (`18dd7fc`). Merge via PR when ready, then transition to task-scoped branches. | `master` | `develop` (proposed) or `master` via PR |
| `develop` | **Proposed** | Shared integration branch for next release candidates. | `master` | `release/*` -> `master` |
| `feature/<scope>-<ticket>` | **Proposed** | Short-lived feature work (e.g., `feature/auth-argon2id`, `feature/sync-outbox`). | `develop` | `develop` (via PR) |
| `fix/<scope>-<issue>` | **Proposed** | Bug fixes targeting upcoming release (e.g., `fix/backup-restore-columns`). | `develop` | `develop` (via PR) |
| `docs/<topic>` | **Proposed** | Documentation updates (e.g., `docs/architecture-update`). | `develop` / `master` | `develop` / `master` (via PR) |
| `release/v<major>.<minor>.<patch>` | **Proposed** | Release stabilization, version bump (`pubspec.yaml`), QA verification, no new features. | `develop` | `master` + back-merge to `develop` |
| `hotfix/v<major>.<minor>.<patch>` | **Proposed** | Urgent production defect fix from a tagged release. | `master` | `master` + back-merge to `develop` |

---

## 4. Pull Request, Code Review & CI Gate Workflow

### 4.1 Recommended Pull Request Process

1. **Create Scoped Branch**: Branch from up-to-date `develop` (or `master` for hotfixes/docs). Keep branches small and focused.
2. **Commit Convention**: Use Conventional Commits matching existing repo history (`feat:`, `fix:`, `ui:`, `docs:`, `ci:`, `refactor:`, `test:`).
3. **Local Pre-PR Checks**:
   ```powershell
   flutter pub get
   dart analyze --fatal-warnings
   flutter test
   ```
4. **Open Pull Request**:
   - Summarize scope, linked issue/finding ID (e.g., `AUD-07`, `SEC-P1-01`), schema migration impact, and test results.
   - Never attach local SQLite database files (`*.db`, `*.sqlite*`) or plaintext backup `.json` files to PRs.
5. **Automated CI Gate (Recommended Improvement to `validate.yml`)**:
   - Update `.github/workflows/validate.yml` to trigger on `pull_request` and `push` to `master` / `develop`, running both `dart analyze --fatal-warnings` and `flutter test`.
6. **Peer Code Review**:
   - Require at least **1 approving review** (2 for database schema migrations, `crypto_utils.dart`, `auth_repository.dart`, or `transaction_repository.dart`).
   - Verify no regression to local-first offline operation.
7. **Merge Strategy**:
   - **Squash and merge** for `feature/*`, `fix/*`, and `docs/*` into `develop` to keep history clean.
   - **Merge commit (no fast-forward)** from `release/*` or `hotfix/*` into `master` for clear release auditability.

---

## 5. Conflict Resolution Guidelines

1. **Sync Regularly**: Rebase or merge `develop` into active feature branches frequently to keep diffs small:
   ```powershell
   git fetch origin
   git rebase origin/develop
   ```
   *(Use `git merge origin/develop` instead of `rebase` if multiple developers share the same feature branch.)*
2. **High-Contention Files Requiring Extra Care**:
   - `lib/core/database/database_tables.dart` & `app_database.dart`: Never reorder or reuse schema version numbers; verify `PRAGMA foreign_keys = ON` and test upgrade paths.
   - `lib/providers/database_provider.dart` & `lib/providers/auth_provider.dart`: Ensure every new repository/provider is wired into `_syncUserFinancialData` and `_resetFinancialData`.
   - `pubspec.yaml` & `pubspec.lock`: Resolve version conflicts by merging `pubspec.yaml` cleanly and re-running `flutter pub get` to regenerate `pubspec.lock`.
3. **Post-Conflict Mandatory Re-Verification**: Always re-run `dart analyze --fatal-warnings` and `flutter test` after resolving any merge/rebase conflict.

---

## 6. Release Process (Aligned with `.github/workflows/release.yml`)

1. Branch `release/vX.Y.Z` from `develop`.
2. Update `version: X.Y.Z+build` in `pubspec.yaml` and update `docs/12_Release_Notes.md`.
3. Run full validation (`dart analyze --fatal-warnings`, `flutter test`, and target platform smoke tests).
4. Complete `docs/15_Project_Signoff_Document.md`.
5. Merge `release/vX.Y.Z` into `master` via PR (and back-merge into `develop`).
6. Create and push annotated tag `vX.Y.Z` on `master`:
   - Pushing `v*` automatically triggers `.github/workflows/release.yml` to build Windows (`.exe`/`.zip`), Linux (`.deb`/`.zip`/`.tar.gz`), macOS (`.dmg`/`.zip`), Android (`.apk`), and iOS (`.ipa` unsigned) and attach them to a GitHub Release.

---

## 7. Related Documents

- [Project Structure Documentation](PROJECT_STRUCTURE.md)
- [Project Architecture Documentation](PROJECT_ARCHITECTURE.md)
- [09 - Production Deployment Guide](09_Production_Deployment_Guide.md)
- [12 - Release Notes](12_Release_Notes.md)
