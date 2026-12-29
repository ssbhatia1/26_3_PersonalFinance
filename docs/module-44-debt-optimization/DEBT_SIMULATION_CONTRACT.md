# Module 44 — Debt Simulation Contract

**Status:** Source contract for the current local Flutter planner and backend planner service. This is a hypothetical planning model, not a lender statement or contractual payment schedule.

## 1. Data flow and ownership

### Flutter

`DebtPlannerNotifier` obtains the authenticated local user ID, asks the loan repository for that user's loans, accounts, and repayment history, then calls `DebtOptimizationService.buildPlans`. The current Flutter provider does **not** call the backend debt-planner API. Repayment history is summarized for display; it does not reconstruct the current balance or drive the projection.

### Backend

`DebtPlannerController` obtains the owner ID from `CurrentUserContext`. `DebtPlannerService` queries loans using `findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc(ownerId)` and owner-scoped repayment totals. The simulation request contains only an extra-payment amount, not loan IDs or owner IDs. Therefore, the backend selects the authenticated owner's loans and does not accept client-selected loan IDs.

Both implementations calculate from inputs in memory. The debt planner has no write operation: it does not update loans, add loan repayments, change account balances, or create transactions.

## 2. Eligibility and input semantics

Only active, borrowed liabilities with a positive stored outstanding principal, non-negative APR, and supported fixed-rate behavior are simulated. Lent loans and closed loans remain visible in summaries but are excluded from payoff strategies. Loans with flexible/variable interest are excluded because this model does not forecast rate changes.

### Outstanding principal

- Flutter uses the persisted `Loan.outstandingBalance` as the starting principal.
- Backend uses `LoanEntity.outstandingMinor` as the starting principal.
- Historical repayment rows are reported as history only; they are not subtracted from principal a second time.
- The value is a current principal balance, not a balance reconstructed from the original principal and payment records.

### Minimum monthly payment

1. If a positive EMI is stored, that amount is used and the source is `stored_emi`.
2. If EMI is absent/non-positive and original principal plus positive term are present, a reducing-balance EMI is estimated from the original principal, stored APR, and term, and the source is `derived_reducing_emi`.
3. Otherwise, the loan is excluded.

The estimated EMI formula is:

```text
monthlyRate = annualAPR / 1200
EMI = principal × monthlyRate × (1 + monthlyRate)^term
      / ((1 + monthlyRate)^term − 1)
```

At zero APR, the estimate is `principal / term`. The result is rounded to the currency's minor unit using half-up rounding. This is an estimate based on the recorded original principal, APR and term—not a contractual minimum or a lender-confirmed payment. The UI displays the payment source.

A loan is excluded as non-amortizing when its minimum payment is less than or equal to the first month's rounded interest. A payment must exceed interest to reduce principal under this model.

## 3. Monthly calculation

For each month, for each active simulated balance:

```text
interestMinor = HALF_UP(remainingPrincipalMinor × annualAPR / 1200)
amountDueMinor = remainingPrincipalMinor + interestMinor
```

Interest is calculated monthly on the balance at the start of that month. This is a nominal APR divided by 12 model. It does not implement daily accrual, lender-specific day-count conventions, payment-date timing, compounding conventions other than the monthly balance progression, or rate resets.

Payment is applied interest-first, then principal:

```text
interestPaid = min(payment, accruedInterest)
principalPaid = min(payment − interestPaid, remainingPrincipal)
newPrincipal = remainingPrincipal − principalPaid
```

The scheduled payment is capped at amount due. Therefore, a final scheduled payment can be smaller than the recorded minimum. A paid-off loan's `payoffMonth` is one-based. A strategy's `totalMonths` is the month in which the final simulated loan is paid off.

## 4. Strategies and payment budget

### Baseline

Each month the available budget is the sum of the stored/estimated minimums for currently active loans. Each active loan receives up to its minimum and amount due. The baseline does not keep a fixed total payment after a loan closes; its monthly budget falls as minimums disappear.

### Avalanche and Snowball

At simulation start, these strategies set a fixed monthly budget:

```text
rolloverBudget = sum(initial monthly minimums) + extraMonthlyPayment
```

Each month, minimum payments are allocated first to each active loan. Any remaining budget is allocated to active loans in strategy order, capped by each loan's remaining amount due. Keeping the initial budget constant means the paid-off loan's freed minimum is rolled into the target debt on subsequent months, along with any user-entered extra payment.

- **Avalanche:** highest APR first; ties break by lower remaining principal, then loan ID.
- **Snowball:** lowest remaining principal first after minimum payments; ties break by higher APR, then loan ID.

The displayed payoff order records the order in which loans actually reach zero, not just their initial priority sort.

## 5. Rounding and currency

Calculations use integer minor units after converting Flutter major-unit loan values. Each currency is simulated in a separate plan; balances are never summed or exchanged across currencies.

Flutter conversion uses `AccountValidation.toMinorUnits` / `fromMinorUnits`. The exponent map is now:

- **0 digits:** BIF, CLP, DJF, GNF, ISK, JPY, KMF, KRW, PYG, RWF, UGX, VND, VUV, XAF, XOF, XPF.
- **3 digits:** BHD, IQD, JOD, KWD, LYD, OMR, TND.
- **2 digits:** other supported currencies.

Both monthly-interest rounding and major-to-minor conversions use half-up behavior for non-negative financial inputs. For example, one INR paise of principal at 600% APR accrues `0.5` paise in a month, which rounds to one paise. Cross-currency exchange rates are not used.

The backend stores and simulates `*_minor` integer amounts and rounds interest with `RoundingMode.HALF_UP`. The simulation POST accepts a currency-to-minor-unit map (`extraMonthlyPaymentMinorByCurrency`) so each plan receives an amount in its own currency exponent. Currencies omitted from the map receive zero extra payment; unknown portfolio currencies, malformed currency codes, null values, and negative amounts are rejected. The legacy scalar `extraMonthlyPaymentMinor` remains supported for compatibility on a single-currency portfolio, but a positive scalar on a multi-currency portfolio is rejected as ambiguous. The overview GET retains the scalar query parameter with the same multi-currency ambiguity guard. Flutter accepts one major-unit amount and converts it separately for each currency, matching the map semantics (for example, a major-unit amount of 100 maps to 10000 INR minor units and 100 JPY minor units). The Flutter UI still calculates locally and does not call the remote endpoint.

## 6. Completion horizon and reconciliation

The simulation stops after at most 600 months. If all loans are paid, the result reports completion and:

```text
totalPaid = totalPrincipalPaid + totalInterestPaid
```

When the horizon is reached without payoff, `completedWithinHorizon` is false and `totalMonths` is 600. The current per-loan `payoffMonth` field also uses 600 as the sentinel for “not paid within horizon”; consumers must check `completedWithinHorizon` and the loan's actual status rather than interpreting that sentinel as a confirmed payoff date. The strategy response does not include a separate ending-balance field.

For a complete one-loan example with INR 100.00 principal, 12% fixed APR and INR 51.00 minimum:

| Month | Opening principal | Interest (rounded) | Payment | Principal reduction | Closing principal |
|---:|---:|---:|---:|---:|---:|
| 1 | INR 100.00 | INR 1.00 | INR 51.00 | INR 50.00 | INR 50.00 |
| 2 | INR 50.00 | INR 0.50 | INR 50.50 | INR 50.00 | INR 0.00 |

Totals: principal INR 100.00 + interest INR 1.50 = paid INR 101.50; payoff month 2.

For the shared two-loan strategy fixture: INR 10.00 at 0% APR with INR 1.00 minimum, and INR 20.00 at 12% APR with INR 1.00 minimum, plus INR 30.00 extra. Month-one interest is INR 0.20. Both strategies pay INR 30.00 principal and INR 0.20 interest in month one. Avalanche order is `large_high`, `small_zero`; Snowball order is `small_zero`, `large_high`. Total paid is INR 30.20 in either strategy.

## 7. Unsupported / excluded cases

- Flexible/variable-rate loans (now explicitly excluded).
- Negative APR, zero/non-positive balance, missing usable EMI inputs, or a payment that does not exceed rounded monthly interest.
- Fees, late fees, prepayment charges, penalties, grace periods, promotional rates, rate changes, daily accrual, irregular payment dates, missed payments, and lender-specific allocation rules.
- Currency conversion and combining liabilities from different currencies.
- Contractual minimum-payment interpretation when EMI is missing; derived EMI is only an estimate.
- Payoff guarantees beyond the 600-month horizon.

## 8. API and parity contract

Routes are `GET /api/v1/debt-planner/overview?extraMonthlyPaymentMinor=...` and `POST /api/v1/debt-planner/simulate` with either the legacy `{ "extraMonthlyPaymentMinor": ... }` shape or `{ "extraMonthlyPaymentMinorByCurrency": { "INR": 10000, "JPY": 100 } }`. Both derive owner identity from the authenticated principal. No client loan IDs are accepted. The focused Dart and Java tests use identical single-currency minor-unit fixtures for fixed APR, strategy order, extra payment, rounding and payoff totals, and now verify that one major-unit-equivalent extra amount converts to the correct minor-unit amount in each currency group. This is algorithm/contract parity; the Flutter provider is not yet wired to invoke the backend endpoint.

## 9. Non-mutation guarantee

The planner is a read-only projection. It may read loan/account/repayment data and return summaries, but it must not call loan update/save, repayment creation, transaction creation, or account-balance mutation paths. Actual repayments remain the responsibility of the existing loan repayment flow.
