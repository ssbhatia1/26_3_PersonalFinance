import '../../../../core/utils/currency_formatter.dart';

class HouseholdRoles {
  HouseholdRoles._();

  static const String owner = 'owner';
  static const String admin = 'admin';
  static const String contributor = 'contributor';
  static const String viewer = 'viewer';

  static const List<String> assignable = [admin, contributor, viewer];

  static String label(String role) => switch (role) {
    owner => 'Owner',
    admin => 'Admin',
    contributor => 'Contributor',
    viewer => 'Viewer',
    _ => role,
  };
}

class HouseholdSharePermissions {
  HouseholdSharePermissions._();

  static const String view = 'view';
  static const String transact = 'transact';
  static const String manage = 'manage';

  static const List<String> all = [view, transact, manage];

  static String label(String permission) => switch (permission) {
    view => 'View only',
    transact => 'Can transact',
    manage => 'Manage',
    _ => permission,
  };
}

class Household {
  final String id;
  final String name;
  final String createdByUserId;
  final String myRole;
  final int activeMemberCount;
  final int sharedAccountCount;
  final Map<String, double> totalsByCurrency;
  final DateTime createdAt;

  const Household({
    required this.id,
    required this.name,
    required this.createdByUserId,
    required this.myRole,
    required this.activeMemberCount,
    required this.sharedAccountCount,
    required this.totalsByCurrency,
    required this.createdAt,
  });

  bool get canManageMembers =>
      myRole == HouseholdRoles.owner || myRole == HouseholdRoles.admin;
}

class HouseholdMember {
  final String id;
  final String householdId;
  final String userId;
  final String? displayName;
  final String? invitedEmail;
  final String role;
  final String status;
  final DateTime joinedAt;

  const HouseholdMember({
    required this.id,
    required this.householdId,
    required this.userId,
    required this.displayName,
    required this.invitedEmail,
    required this.role,
    required this.status,
    required this.joinedAt,
  });

  bool get isActive => status == 'active';
}

class SharedHouseholdAccount {
  final String shareId;
  final String householdId;
  final String accountId;
  final String ownerUserId;
  final String accountName;
  final String accountType;
  final String currencyCode;
  final double currentBalance;
  final String permission;
  final DateTime sharedAt;

  const SharedHouseholdAccount({
    required this.shareId,
    required this.householdId,
    required this.accountId,
    required this.ownerUserId,
    required this.accountName,
    required this.accountType,
    required this.currencyCode,
    required this.currentBalance,
    required this.permission,
    required this.sharedAt,
  });

  String get formattedBalance =>
      CurrencyFormatter.format(currentBalance, symbol: '$currencyCode ');
}

class HouseholdDetail {
  final Household household;
  final List<HouseholdMember> members;
  final List<SharedHouseholdAccount> sharedAccounts;
  final String syncNotice;

  const HouseholdDetail({
    required this.household,
    required this.members,
    required this.sharedAccounts,
    required this.syncNotice,
  });
}

class HouseholdTransactionItem {
  final String id;
  final String accountId;
  final String accountName;
  final String ownerUserId;
  final String type;
  final double amount;
  final String currencyCode;
  final String description;
  final DateTime date;

  const HouseholdTransactionItem({
    required this.id,
    required this.accountId,
    required this.accountName,
    required this.ownerUserId,
    required this.type,
    required this.amount,
    required this.currencyCode,
    required this.description,
    required this.date,
  });
}
