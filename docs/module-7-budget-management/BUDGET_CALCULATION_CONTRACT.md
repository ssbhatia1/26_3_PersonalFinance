# Budget Calculation Contract

## Scope and money

Budgets have exactly one scope: `overall`, `category`, or `account`. Category scope matches the transaction category; account scope matches the transaction source account; overall scope matches all eligible source accounts. Each budget is calculated separately by its ISO 4217 currency. Totals across currencies are not meaningful without a disclosed exchange-rate source and conversion date, so callers must group totals by currency.

The local SQLite ledger and legacy budget limit retain their existing `REAL` values. A resolved budget also stores `amount_limit_minor` as an integer and the explicitly selected `currency_code`. Currency exponent is the ISO 4217 default fraction digits: for example JPY 0, INR/USD 2, KWD 3. Conversion from a reviewed legacy `REAL` uses round-half-up to the currency's minor-unit exponent. The original `amount_limit` is never rewritten. Backend APIs accept integer minor units directly; they do not convert major-unit decimals.

## Eligibility and dates

Only transactions with type `expense`, status `completed`, `is_deleted = 0` locally, and `deleted_at IS NULL` on the server count. Pending, failed/cancelled/reversed, income, transfer, and deleted transactions do not count. Transaction currency must equal the budget currency. Account-scoped budgets additionally require the source account ID to equal the selected budget account.

Budget start and end dates are inclusive. SQLite transaction dates are compared as stored local date-time ISO strings against budget start/end values. PostgreSQL uses inclusive `local_date >= start_date AND local_date <= end_date`. Monthly backend budgets must span the complete calendar month. Recurring budgets retain prior records and should not duplicate an existing active period. Local weekly renewal creates the Monday-through-Sunday week containing the first day of the requested month; it creates only that one weekly instance per call. Monthly and yearly renewal create the requested calendar month and year respectively. Repeated weekly occurrences across a month remain unimplemented.

## Results and unresolved records

`spent` is the sum of eligible expense amounts in the budget currency. `remaining = limit - spent` and may be negative. Utilization is `spent / limit * 100`, rounded to two decimal places half-up in the backend; display progress may clamp its visual fraction, but the underlying calculation does not.

Rows marked `legacy_unresolved` are excluded from currency-based spending and sync eligibility. Their owner, account, currency, and integer minor amount remain unset until a user reviews the row. Resolution requires explicit currency selection and, for account scope, an active matching-currency account. Persistence changes resolution state only after validation and retains the original `REAL` amount.

Dashboard budget summaries include only budgets whose resolved `currency_code` matches the selected display currency. Budgeted, spent, and remaining values use that same filtered set; when none match, each is zero. Currency totals are never added across currencies and no exchange rate is inferred. Unresolved legacy budgets are omitted from these summaries.

Recurring local budgets create discrete occurrences. Weekly occurrences run Monday through Sunday, monthly occurrences cover the calendar month, and yearly occurrences cover the calendar year; all boundaries are inclusive. Catch-up creates every occurrence whose start falls on or before the requested current date/month-end cutoff, depending on interval (weekly uses the requested day; monthly/yearly use the end of the requested month). Occurrence generation is transactional and checks an active row with matching scope, account, category, currency, start, and end before inserting. Existing schema has no recurrence-until field, so the source occurrence's `end_date` is the end of its own budget period, not a recurrence stop date. Unresolved legacy recurring rows never generate occurrences.
