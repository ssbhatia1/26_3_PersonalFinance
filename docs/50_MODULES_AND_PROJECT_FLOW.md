# Personal Finance: Module Guide and Project Flow

This document explains the proposed 50-module catalog in plain language and summarizes how a typical change moves through the application. Module status is maintained separately in [50_MODULE_IMPLEMENTATION_TRACKER.md](./50_MODULE_IMPLEMENTATION_TRACKER.md);

## Project flow

The application is designed local-first. Flutter screens use Riverpod providers and feature repositories. Repositories save supported user changes in SQLite so core workflows can work offline. When a local record is linked to an authenticated backend user, the repository can enqueue a sync operation. The synchronization coordinator sends supported operations to the Spring Boot API. The backend authenticates the request, derives the owner from the principal, validates the operation, and stores it in PostgreSQL. The app can then pull server changes and apply them locally.

```mermaid
flowchart TD
    User --> Screens[Flutter screens]
    Screens --> Providers[Riverpod providers]
    Providers --> Repositories[Feature repositories]
    Repositories --> SQLite[(SQLite local data)]
    Repositories --> Outbox[Sync outbox]
    Outbox --> Coordinator[Sync coordinator]
    Coordinator --> API[Spring Boot API]
    API --> Auth[Authentication and owner checks]
    Auth --> Services[Feature services]
    Services --> PostgreSQL[(PostgreSQL)]
    PostgreSQL --> ChangeLog[Sync change log]
    ChangeLog --> Coordinator
    Coordinator --> SQLite
```

For a typical expense, the user enters the amount, account, category, and date. The transaction repository validates and persists it locally and applies the corresponding account balance effect. If the record is linked for synchronization, the repository queues an outbox operation in the local database transaction. When connected, the coordinator pushes it; the backend checks authentication, ownership, and business rules before persisting it. A second linked device can pull the server change and apply it locally. Runtime and cross-device behavior must be verified by the relevant tests before being described as complete.

Transactions are the canonical ledger workflow. Income, expenses, and transfers are transaction types. Accounts and categories are referenced by transactions. Budgets, dashboards, reports, and analytics derive read-only summaries from financial records. Sync and backup depend on stable identifiers, owner isolation, and data contracts shared by local and server stores.

## Module guide

### Core finance

1. **Dashboard** — Summarizes balances, spending, budgets, goals, and other key information.
2. **Account Management** — Creates and manages cash, bank, savings, and credit accounts and their balances.
3. **Transaction Management** — Records, edits, and reviews financial activity.
4. **Income Management** — Tracks money coming in, such as salary. In this application, income uses the transaction workflow.
5. **Expense Management** — Tracks money going out through the transaction workflow.
6. **Category Management** — Organizes income and expenses into categories such as Food or Salary.
7. **Budget Management** — Sets spending limits and compares actual spending with them.
8. **Recurring Transactions** — Schedules repeated income or expenses, such as monthly rent.
9. **Loan Management** — Records loans and tracks their terms and outstanding balances.
10. **Loan Repayment Management** — Records repayments and updates loan balances and payment history.
11. **Savings Goals** — Sets savings targets and tracks progress toward them.
12. **Investment Portfolio Tracking** — Records investments and monitors their values.
13. **Net Worth Management** — Estimates assets minus liabilities.
14. **Financial Calendar** — Shows scheduled payments, repayments, and financial events by date.
15. **Bill Management** — Tracks upcoming bills and payment status.
16. **Debt Management** — Tracks debts and amounts owed outside loan workflows.
17. **Transfer Management** — Records money moved between the user's accounts.
18. **Transaction Attachments** — Attaches receipts or documents to transactions.
19. **Basic Financial Reports** — Summarizes income, expenses, balances, and category spending.
20. **Data Export** — Saves supported financial information in formats such as CSV or PDF.
21. **Local Backup and Restore** — Saves app data locally and restores it later.
22. **Offline Finance Management** — Keeps core finance workflows usable without internet access.
23. **Profile Management** — Manages user profile information.
24. **Application Settings** — Configures preferences such as appearance, currency, and app behavior.
25. **Theme Management** — Chooses the app's visual theme.
26. **Search and Filtering** — Finds records by text, dates, categories, accounts, and other filters.
27. **Transaction History** — Browses past transactions over time.
28. **Basic Notifications** — Shows reminders and simple alerts.
29. **Financial Notes** — Saves notes related to financial activity.
30. **Data Management** — Reviews or manages stored financial data.
31. **Multi-Device Synchronization** — Keeps supported data consistent across linked devices.
32. **Encrypted Cloud Backup** — Stores an encrypted backup remotely and restores it when needed.
33. **Advanced Analytics** — Finds deeper patterns in spending, income, and balances.
34. **Advanced Financial Reports** — Provides detailed reports with additional breakdowns and comparisons.

### Advanced and paid-proposal modules

35. **Financial Forecasting** — Estimates future balances or cash flow using past data and stated assumptions.
36. **AI Financial Assistant** — Answers questions or provides insights based on available financial data.
37. **Smart Expense Categorization** — Suggests categories based on expense details or prior choices.
38. **Receipt OCR and Extraction** — Reads receipt images and suggests merchant, date, and amount details for review.
39. **Statement Import and Reconciliation** — Imports bank statements, matches entries, and helps investigate differences.
40. **Advanced Budget Intelligence** — Provides deeper budget analysis and suggestions.
41. **Smart Spending Alerts** — Notifies users about unusual spending or important budget changes.
42. **Advanced Investment Analytics** — Analyzes investment performance, returns, and risk.
43. **Goal Planning and Optimization** — Compares savings plans or contribution schedules for a goal.
44. **Debt Optimization Planner** — Compares possible debt repayment strategies.
45. **Tax Planning and Tax Reports** — Organizes tax-related information and estimates or reports relevant totals.
46. **Multi-Currency Management** — Tracks different currencies and, where supported, converts them using exchange rates.
47. **Household Finance Management** — Shares selected financial information with household members under defined roles.
48. **Advanced Automation and Rules** — Creates rules for supported financial workflows.
49. **Subscription and Financial Commitment Analyzer** — Identifies recurring commitments and helps review their costs.
50. **Premium Support and Advanced Data Services** — Provides support workflows and any additional product data services.

## Status note

These descriptions explain the intended module responsibilities. Refer to the tracker for current implementation status and known gaps. A module may share code with other modules; for example, income, expenses, and transfers use the transaction feature rather than requiring separate ledger implementations. Paid labels are proposals and do not imply that an entitlement system is active.
