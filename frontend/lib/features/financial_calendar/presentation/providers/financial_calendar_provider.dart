import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../loans/data/models/loan_repayment.dart';
import '../../../loans/presentation/providers/loan_provider.dart';
import '../../../recurring_transactions/presentation/providers/recurring_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';
import '../../data/models/financial_calendar_event.dart';
import '../../data/services/financial_calendar_service.dart';

final financialCalendarEventsProvider =
    FutureProvider<List<FinancialCalendarEvent>>((ref) async {
      final ownerId = ref.watch(authProvider).user?.id;
      if (ownerId == null || ownerId.isEmpty) return [];

      ref.watch(accountProvider);
      ref.watch(loanProvider);

      final transactions = await ref.watch(allTransactionsProvider.future);
      final allPayments = await ref.watch(paymentRecordsProvider('all').future);
      final accounts = await ref
          .watch(accountRepositoryProvider)
          .getAllAccounts(userId: ownerId);
      final accountIds = accounts.map((account) => account.id).toSet();
      final paymentRecords = allPayments
          .where((payment) => accountIds.contains(payment.sourceAccountId))
          .toList();
      final loanRepository = ref.watch(loanRepositoryProvider);
      final loans = await loanRepository.getAllLoans(userId: ownerId);
      final repaymentLists = await Future.wait(
        loans.map(
          (loan) => loanRepository.getLoanRepayments(loan.id, userId: ownerId),
        ),
      );
      final repayments = repaymentLists
          .expand<LoanRepayment>((items) => items)
          .toList();

      return const FinancialCalendarService().buildEvents(
        transactions: transactions,
        paymentRecords: paymentRecords,
        loans: loans,
        repayments: repayments,
        currencyByAccountId: {
          for (final account in accounts) account.id: account.currency,
        },
        today: DateTime.now(),
      );
    });
