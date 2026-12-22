# Personal Finance Free and Paid Features

**Document type:** Product proposal  
**Status:** Proposed tiers; no subscription or entitlement system is implemented  
**Product principle:** Keep essential money management local-first and usable offline

This checklist proposes a free plan and a paid plan for the Personal Finance project. It reflects the repository's current product direction and separates features already present in the app from future premium ideas. It does not claim that planned features are available today.

## Free version - Personal Finance Essentials

The free version should remain useful without a cloud subscription. Core records stay on the user's device and everyday finance workflows continue offline.

- [x] **1. Dashboard and net worth** - View account totals, liabilities, income and expense summaries, and current financial overview cards. **Available locally.**
- [x] **2. Accounts and balances** - Track cash, bank, card, loan, and investment accounts; adjust and review balances. **Available locally.**
- [x] **3. Transactions** - Record income, expenses, transfers, and adjustments; search and filter transaction history. **Available locally.**
- [x] **4. Categories** - Use built-in income, expense, and transfer categories and create custom categories. **Available locally.**
- [x] **5. Budgets** - Set category and overall spending limits and review progress. **Available locally; user isolation needs correction before a production release.**
- [x] **6. Recurring transactions** - Set repeating income and expenses, review due items, and record payment activity. **Available locally; background execution and some data-isolation controls are incomplete.**
- [x] **7. Loans and repayments** - Track borrowed and lent balances, repayment dates, and principal/interest splits. **Available locally; repayment atomicity needs improvement.**
- [x] **8. Savings goals** - Set targets, follow milestones, and connect contributions to account activity. **Available locally; isolation and backup issues need correction.**
- [x] **9. Investment tracking** - Track supported investment types, value changes, returns, and maturity information. **Available locally.**
- [x] **10. Attachments** - Attach and preview local files with transaction records. **Available locally; attachments are not included in current JSON backups.**
- [x] **11. Standard reports** - Review existing charts and summaries for spending, cash flow, budgets, goals, and investments. **Available locally; report isolation and pagination need correction.**
- [x] **12. Export and personal backup tools** - Use existing PDF statements, CSV tools, and JSON backup/restore. **Available locally; backup security and restore correctness need work before production use.**
- [x] **13. Offline use** - Continue using core finance workflows from the local database without a network connection. **Available locally.**
- [x] **14. Appearance and profile settings** - Use the existing themes, profile, and preferences. **Available locally; local authentication has security work remaining.**

The checked items above indicate that related functionality exists in the current codebase. They do not indicate that each feature has passed a production readiness review.

## Paid version - Personal Finance Plus

The paid version should add convenience, automation, and optional connected services. These are **proposed premium features and are not implemented today**.

- [ ] **15. Optional multi-device sync** - Securely sync selected records across a user's devices, with conflict handling and a clear sync status. Keep local-only mode available.
- [ ] **16. Encrypted cloud backup and restore** - Schedule backups, retain restore points, and let the user choose what is backed up. Never include credentials or private keys in exports.
- [ ] **17. Advanced reports** - Build custom date, account, category, and comparison reports; save report views and export them on a schedule.
- [ ] **18. Bank statement import and reconciliation** - Import supported statement formats, preview matches, identify duplicates, and let the user confirm changes before posting.
- [ ] **19. Receipt capture and extraction** - Capture a receipt and suggest merchant, date, and amount for user review before saving.
- [ ] **20. Categorization rules and spending alerts** - Create user-defined rules, recurring-bill reminders, and configurable threshold alerts.
- [ ] **21. Multi-currency conversion** - Show account currencies consistently and provide conversions using a disclosed exchange-rate source and timestamp.
- [ ] **22. Scheduled device notifications** - Deliver recurring payment, bill, and budget alerts when the app is not open, subject to device permissions.
- [ ] **23. Household sharing** - Share selected accounts, budgets, or goals with named household members and explicit role-based access.
- [ ] **24. Advanced planning tools** - Add scenario comparisons for cash flow, savings goals, loan payoff, and investment performance without changing recorded balances.
- [ ] **25. Connected financial services** - Offer supported bank data connections or integrations only where available, with explicit consent and an easy disconnect path.
- [ ] **26. Premium support** - Provide a defined support channel and response expectations for subscription customers.

Premium features should enhance workflows rather than unlock basic access to a user's own records. Prices, storage limits, supported institutions, and service regions are undecided and should be set only after implementation and operating costs are known.

## Rules for both plans

- **Privacy and safety are not paid upgrades.** Authentication, authorization, tenant isolation, secure storage, and essential audit records must protect every user on every plan.
- **Keep the core local-first.** Users must be able to record and review their finances offline. Paid online features remain optional.
- **Do not hold a user's data hostage.** Keep basic export and access to existing records available if a subscription expires or is cancelled.
- **Do not remove or hide financial history on downgrade.** Existing data remains readable and exportable; explain any premium-only create or automation limits before downgrade.
- **Make sharing opt-in.** Household access must have explicit grants, revocation, and clear visibility into what is shared.
- **Be transparent about automation.** Imported, extracted, categorized, or converted values require a clear source and user review where they can affect the ledger.
- **Avoid unapproved limits.** Account, transaction, attachment, sync, or retention limits need product approval and must not interrupt access to historical records.

## Readiness before offering paid services

The repository's audit documents unresolved concerns in user-data isolation, local authentication, backup contents, restore behavior, and some financial mutation workflows. These concerns affect the product as a whole and must be addressed before cloud sync, household sharing, or paid backup is offered. The subscription UI, payment processing, entitlements, cloud sync service, encrypted backup service, and premium feature gates are not currently implemented.

No prices or launch commitments are made by this proposal. The free and paid split should be revisited after security remediation, feature implementation, and product review.
