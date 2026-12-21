import '../../features/accounts/data/models/account.dart';
import '../../features/investments/data/models/investment.dart';
import '../../features/loans/data/models/loan.dart';

class LocalCurrencyMetrics {
  final double totalAssets;
  final double totalLiabilities;
  final double netWorth;
  final double totalBank;
  final double totalCash;
  final double totalInvestments;
  final Set<String> matchingAccountIds;
  final List<Investment> matchingInvestments;

  const LocalCurrencyMetrics({
    required this.totalAssets,
    required this.totalLiabilities,
    required this.netWorth,
    required this.totalBank,
    required this.totalCash,
    required this.totalInvestments,
    required this.matchingAccountIds,
    required this.matchingInvestments,
  });

  double get liquidAssets => totalBank + totalCash;
}

class CurrencyMetricsCalculator {
  CurrencyMetricsCalculator._();

  static const Map<String, String> _symbolToCode = {
    '₹': 'INR',
    r'$': 'USD',
    '€': 'EUR',
    '£': 'GBP',
    '¥': 'JPY',
  };

  static const Map<String, String> _codeToSymbol = {
    'USD': r'$',
    'EUR': '€',
    'GBP': '£',
    'JPY': '¥',
    'INR': '₹',
  };

  static String codeForSymbol(String symbol, {String defaultCode = ''}) =>
      _symbolToCode[symbol] ?? defaultCode;

  static String symbolForCode(String code, String fallback) {
    final normalized = code.trim().toUpperCase();
    return _codeToSymbol[normalized] ??
        (normalized.isEmpty ? fallback : '$normalized ');
  }

  /// Computes assets, liabilities, liquid cash/bank, and investments strictly
  /// within a single [currencyCode] (and optional [accountId] filter), never
  /// mixing currencies or fabricating FX conversion rates.
  static LocalCurrencyMetrics computeLocalMetrics({
    required String currencyCode,
    required List<Account> accounts,
    required List<Investment> investments,
    required List<Loan> loans,
    String? accountId,
  }) {
    final normalizedCurrency = currencyCode.trim().toUpperCase();
    final matchingAccounts = accounts.where((account) {
      if (account.currency.trim().toUpperCase() != normalizedCurrency) {
        return false;
      }
      if (accountId != null && account.id != accountId) {
        return false;
      }
      return true;
    }).toList();

    final accountIds = matchingAccounts.map((account) => account.id).toSet();
    double assets = 0;
    double liabilities = 0;
    double bank = 0;
    double cash = 0;
    double investmentTotal = 0;

    for (final account in matchingAccounts) {
      final balance = account.currentBalance;
      if (account.isCreditCard) {
        liabilities += balance.abs();
      } else if (account.isLoan) {
        if (account.type.toLowerCase().contains('lent')) {
          assets += balance.abs();
        } else {
          liabilities += balance.abs();
        }
      } else {
        if (balance >= 0) {
          assets += balance;
        } else {
          liabilities += balance.abs();
        }
        final type = account.type.toLowerCase();
        if (type.contains('cash')) {
          cash += balance > 0 ? balance : 0;
        } else if (type.contains('bank') ||
            type.contains('savings') ||
            type.contains('current') ||
            type.contains('salary') ||
            type.contains('upi') ||
            type.contains('wallet')) {
          bank += balance > 0 ? balance : 0;
        } else if (type.contains('fixed') ||
            type.contains('deposit') ||
            type.contains('investment')) {
          investmentTotal += balance > 0 ? balance : 0;
        }
      }
    }

    final matchingInvestments = investments
        .where(
          (investment) =>
              investment.accountId != null &&
              accountIds.contains(investment.accountId),
        )
        .toList();

    for (final investment in matchingInvestments) {
      assets += investment.currentValue;
      investmentTotal += investment.currentValue;
    }

    for (final loan in loans) {
      if (!accountIds.contains(loan.accountId) || loan.status != 'active') {
        continue;
      }
      if (loan.isBorrowed) {
        liabilities += loan.outstandingBalance;
      } else if (loan.isLent) {
        assets += loan.outstandingBalance;
      }
    }

    return LocalCurrencyMetrics(
      totalAssets: assets,
      totalLiabilities: liabilities,
      netWorth: assets - liabilities,
      totalBank: bank,
      totalCash: cash,
      totalInvestments: investmentTotal,
      matchingAccountIds: accountIds,
      matchingInvestments: matchingInvestments,
    );
  }
}
