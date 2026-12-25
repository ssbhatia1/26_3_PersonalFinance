import '../../transactions/data/models/transaction.dart';
import 'automation_rule.dart';

class AutomationService {
  static List<TransactionModel> dryRun(
    AutomationRule rule,
    List<TransactionModel> transactions,
  ) {
    if (!rule.isActive || rule.triggerType != 'expense_over') return [];
    return transactions
        .where(
          (transaction) =>
              transaction.isExpense &&
              transaction.status == 'completed' &&
              transaction.amount > rule.threshold,
        )
        .toList();
  }
}
