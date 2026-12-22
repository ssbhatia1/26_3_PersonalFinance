# Personal Finance — Project Documentation Index

This directory contains the complete technical, architectural, database, security, QA, operational, and handover documentation for the **Personal Finance Management System** (`personal_finance`, branch `trupti`).

---

## 1. Canonical Project Deliverables

| # | Document | ID | Scope & Purpose | Status |
|---:|---|---|---|---|
| 01 | [01_System_Architecture_Document.md](01_System_Architecture_Document.md) | `ARCH-001` | Current local-first architecture, layers, stack, future sync direction, and architectural risks | Complete (Pending Review) |
| 02 | [02_Technical_Design_Document.md](02_Technical_Design_Document.md) | `TDD-002` | Flutter structure, Riverpod providers, repositories, accounting logic, validation, and technical findings | Complete (Pending Review) |
| 03 | [03_Database_Documentation_ER_Diagram.md](03_Database_Documentation_ER_Diagram.md) | `DB-003` | Actual SQLite schema v9, all 17 tables, columns, keys, 20 indexes, Mermaid ER diagram, and schema risks | Complete (Pending Review) |
| 04 | [04_API_Documentation_OpenAPI.md](04_API_Documentation_OpenAPI.md) | `API-004` | Verification of absent HTTP API, internal repository interfaces, and planned future REST endpoints | Complete (Pending Review) |
| 05 | [05_Business_Workflow_Documentation.md](05_Business_Workflow_Documentation.md) | `BWF-005` | End-to-end verified user and financial workflows with Mermaid flowcharts | Complete (Pending Review) |
| 06 | [06_Offline_Synchronization_Documentation.md](06_Offline_Synchronization_Documentation.md) | `SYNC-006` | Local offline persistence vs planned multi-device sync, transactional outbox, conflict & retry design | Complete (Pending Review) |
| 07 | [07_Security_RBAC_Documentation.md](07_Security_RBAC_Documentation.md) | `SEC-007` | Auth, password hashing, session storage, backup exposure, user data isolation, RBAC status, and remediation | Complete (Pending Review) |
| 08 | [08_Test_Execution_Performance_Report.md](08_Test_Execution_Performance_Report.md) | `QA-008` | Test inventory (20 files / 124 declarations), missing SDK execution block, coverage & performance gaps | Complete (`NEEDS VERIFICATION`) |
| 09 | [09_Production_Deployment_Guide.md](09_Production_Deployment_Guide.md) | `DEP-009` | Platform matrix, SDK prerequisites, CI/build commands, packaging scripts, and deployment blockers | Complete (Pending Review) |
| 10 | [10_Backup_Recovery_Rollback_Guide.md](10_Backup_Recovery_Rollback_Guide.md) | `BKP-010` | JSON/CSV/PDF export, backup security & restore bugs, cold DB backup, and rollback procedures | Complete (Pending Review) |
| 11 | [11_User_Admin_Manual.md](11_User_Admin_Manual.md) | `USR-011` | End-user guide and administrator troubleshooting strictly verified against `lib/ui/` | Complete (Pending Review) |
| 12 | [12_Release_Notes.md](12_Release_Notes.md) | `REL-012` | Current repo state (`1.0.0+1`, tag `v1.0.0`), verified features, known issues, and roadmap | Complete (Pending Review) |
| 13 | [13_Technical_Handover_Document.md](13_Technical_Handover_Document.md) | `HND-013` | Incoming engineer guide, critical files, commands, prioritized technical debt, and pending work | Complete (Pending Review) |
| 14 | [14_Project_Completion_Report.md](14_Project_Completion_Report.md) | `CMP-014` | Objective-by-objective delivery assessment, gaps, and production-readiness determination | Complete (Pending Review) |
| 15 | [15_Project_Signoff_Document.md](15_Project_Signoff_Document.md) | `SIG-015` | Formal acceptance criteria and blank stakeholder sign-off template (`PENDING`) | Complete (`PENDING` Approval) |
| 16 | [16_DOCUMENTATION_COMPLETENESS_AND_AUDIT_REPORT.md](16_DOCUMENTATION_COMPLETENESS_AND_AUDIT_REPORT.md) | `AUD-016` | Master documentation audit, deliverable checklist, completeness calculation, and git/source verification | Complete |

---

## 1A. Project Structure, Architecture Visuals & Git Workflow Guides

| Document / Diagram | ID | Scope & Purpose | Status |
|---|---|---|---|
| [PROJECT_STRUCTURE.md](PROJECT_STRUCTURE.md) | `STR-001` | Complete verified directory tree, logical group breakdown, and folder responsibilities | Complete |
| [PROJECT_ARCHITECTURE.md](PROJECT_ARCHITECTURE.md) | `ARC-002` | Layered architecture, database architecture, Riverpod/repository data flow, and platform support visuals | Complete |
| [GIT_BRANCHING_STRATEGY.md](GIT_BRANCHING_STRATEGY.md) | `GIT-003` | Verified Git branches/tags, recommended team branching model, PR/review flow, and conflict guidelines | Complete |
| [TEAM_WORK_ALLOCATION.md](TEAM_WORK_ALLOCATION.md) | `TEAM-001` | Three-member parallel workstreams, ownership boundaries, contract-first integration, and validation checklist | Complete |
| [api/SYNC_API_CONTRACT.md](api/SYNC_API_CONTRACT.md) | `SYNC-API-001` | Draft push/pull, identity, ownership, idempotency, revisions, and first-slice payload contract | Draft for Review |
| [FRONTEND_ARCHITECTURE.md](FRONTEND_ARCHITECTURE.md) | `FARC-004` | Flutter feature-based architecture (`app/`, `core/`, `shared/`, `features/`), Riverpod providers, SQLite/local-first storage | Complete |
| [BACKEND_ARCHITECTURE.md](BACKEND_ARCHITECTURE.md) | `BARC-005` | Spring Boot 3.3.4 / Java 21 modular scaffold (`common/`, `features/`), security, validation, PostgreSQL/Flyway placeholders | Complete |
| [MIGRATION_REPORT.md](MIGRATION_REPORT.md) | `MIG-006` | Full-stack reorganization summary, file mapping from flat `lib/` to `frontend/lib/`, import verification, and tool constraints | Complete |
| [diagrams/PROJECT_STRUCTURE.mmd](diagrams/PROJECT_STRUCTURE.mmd) · [SVG](diagrams/PROJECT_STRUCTURE.svg) | — | Mermaid source and vector export for full-stack repository structure | Complete |
| [diagrams/APPLICATION_ARCHITECTURE.mmd](diagrams/APPLICATION_ARCHITECTURE.mmd) · [SVG](diagrams/APPLICATION_ARCHITECTURE.svg) | — | Mermaid source and vector export for layered application architecture | Complete |
| [diagrams/GIT_BRANCHING_WORKFLOW.mmd](diagrams/GIT_BRANCHING_WORKFLOW.mmd) · [SVG](diagrams/GIT_BRANCHING_WORKFLOW.svg) | — | Mermaid source and vector export for Git branching and PR release workflow | Complete |

---

## 2. Preserved Reference Documents

The following earlier analysis and proposal documents are preserved unmodified for historical traceability:

| Document | Scope |
|---|---|
| [01_Repository_Analysis.md](01_Repository_Analysis.md) | Initial Phase 1 static repository discovery and risk identification |
| [02_Requirements_and_Gap_Analysis.md](02_Requirements_and_Gap_Analysis.md) | Phase 2 functional/non-functional requirements and sync gap analysis |
| [03_System_Architecture.md](03_System_Architecture.md) | Initial Phase 2/3 existing vs proposed cloud sync architecture |
| [05_Database_Design.md](05_Database_Design.md) | Initial proposed PostgreSQL + sync metadata database specification |
| [06_API_Documentation.md](06_API_Documentation.md) | Initial proposed REST API specification for optional online sync |
| [07_Security_Architecture.md](07_Security_Architecture.md) | Initial security architecture observations and cloud security requirements |

---

## 3. Root Project Documentation

- [../features.md](../features.md) — Updated module-wise feature catalog classified by implementation status.
- [../prd.md](../prd.md) — Product Requirements Document.
- [../run.md](../run.md) — Local developer setup, validation, and run instructions.
- [../implementation_plan.md](../implementation_plan.md) — Historical Reports Breakdown enhancement plan.
- [../walkthrough.md](../walkthrough.md) — Historical change walkthrough.
- [../README.md](../README.md) — Default Flutter starter README.

---

## 4. Architecture & Verification Ground Rules

- **Local-First Core**: SQLite (`personal_finance_app.db`) remains the operational database; core financial workflows operate without internet connectivity.
- **No Unverified Claims**: No backend HTTP API, cloud database, bank integration, runtime test pass, or performance benchmark is claimed without direct repository/execution evidence.
- **Audit Mode**: Documentation produced strictly via static source inspection without altering Dart application source code, database schema, dependencies, or Git history.
