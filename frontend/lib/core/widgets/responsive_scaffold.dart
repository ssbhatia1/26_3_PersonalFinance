import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/app_colors.dart';
import 'app_logo.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../../features/accounts/presentation/screens/accounts_screen.dart';
import '../../features/transactions/presentation/screens/transactions_screen.dart';
import '../../features/transactions/presentation/screens/transaction_form_screen.dart';
import '../../features/budgets/presentation/screens/budgets_screen.dart';
import '../../features/financial_goals/presentation/screens/goals_screen.dart';
import '../../features/investments/presentation/screens/investments_screen.dart';
import '../../features/loans/presentation/screens/loans_screen.dart';
import '../../features/recurring_transactions/presentation/screens/recurring_screen.dart';
import '../../features/reports/presentation/screens/reports_screen.dart';
import '../../features/settings/presentation/screens/settings_screen.dart';
import '../../features/categories/presentation/screens/categories_screen.dart';
import '../../features/notifications/presentation/screens/notification_center_screen.dart';
import '../../features/backup_restore/presentation/screens/backup_restore_screen.dart';
import '../../features/attachments/presentation/screens/attachments_screen.dart';
import '../../features/synchronization/presentation/providers/sync_provider.dart';
import '../../features/synchronization/presentation/screens/sync_status_screen.dart';
import '../../features/authentication/presentation/providers/auth_provider.dart';
import '../../features/financial_notes/presentation/screens/financial_notes_screen.dart';
import '../../features/financial_calendar/presentation/screens/financial_calendar_screen.dart';
import '../../features/debt_planner/presentation/screens/debt_planner_screen.dart';
import '../../features/tax_planning/presentation/screens/tax_planning_screen.dart';
import '../../features/household/presentation/screens/household_screen.dart';
import '../../features/automation_rules/presentation/screens/automation_rules_screen.dart';
import '../../features/support_services/presentation/screens/support_services_screen.dart';
import '../../features/receipt_ocr/presentation/screens/receipt_ocr_screen.dart';
import '../../features/ai_assistant/presentation/screens/ai_assistant_screen.dart';
import '../../features/multi_currency/presentation/screens/multi_currency_screen.dart';
import '../../features/commitments/presentation/screens/commitment_analyzer_screen.dart';
import '../sync/sync_connectivity_monitor.dart';

class ResponsiveScaffold extends ConsumerStatefulWidget {
  const ResponsiveScaffold({super.key});

  @override
  ConsumerState<ResponsiveScaffold> createState() => _ResponsiveScaffoldState();
}

class _ResponsiveScaffoldState extends ConsumerState<ResponsiveScaffold> {
  int _selectedIndex = 0;
  AppLifecycleListener? _lifecycleListener;
  SyncConnectivityMonitor? _connectivityMonitor;

  @override
  void initState() {
    super.initState();
    final connectivity = Connectivity();
    _connectivityMonitor = SyncConnectivityMonitor(
      checkConnectivity: connectivity.checkConnectivity,
      connectivityChanges: connectivity.onConnectivityChanged,
      onAvailable: () async {
        if (!mounted) return;
        await ref.read(syncOverviewProvider.notifier).syncIfLinkedAndOnline();
      },
    )..start();
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        if (!mounted) return;
        unawaited(
          ref.read(syncOverviewProvider.notifier).syncIfLinkedAndOnline(),
        );
      },
    );
  }

  @override
  void dispose() {
    _lifecycleListener?.dispose();
    unawaited(_connectivityMonitor?.dispose());
    super.dispose();
  }

  final List<Widget> _screens = const [
    DashboardScreen(),
    AccountsScreen(),
    TransactionsScreen(),
    BudgetsScreen(),
    InvestmentsScreen(),
    RecurringScreen(),
    LoansScreen(),
    GoalsScreen(),
    ReportsScreen(),
    SettingsScreen(),
    CategoriesManagementScreen(),
    NotificationCenterScreen(),
    BackupRestoreScreen(),
    AttachmentsScreen(),
    SyncStatusScreen(),
    FinancialNotesScreen(),
    FinancialCalendarScreen(),
    DebtPlannerScreen(),
    TaxPlanningScreen(),
    HouseholdScreen(),
    AutomationRulesScreen(),
    SupportServicesScreen(),
    ReceiptOcrScreen(),
    AiAssistantScreen(),
    MultiCurrencyScreen(),
    CommitmentAnalyzerScreen(),
    SupportServicesScreen(),
  ];

  final List<NavigationDestination> _navDestinations = const [
    NavigationDestination(
      icon: Icon(Icons.dashboard_outlined),
      selectedIcon: Icon(Icons.dashboard),
      label: 'Home',
    ),
    NavigationDestination(
      icon: Icon(Icons.account_balance_wallet_outlined),
      selectedIcon: Icon(Icons.account_balance_wallet),
      label: 'Accounts',
    ),
    NavigationDestination(
      icon: Icon(Icons.receipt_long_outlined),
      selectedIcon: Icon(Icons.receipt_long),
      label: 'Transactions',
    ),
    NavigationDestination(
      icon: Icon(Icons.pie_chart_outline),
      selectedIcon: Icon(Icons.pie_chart),
      label: 'Budgets',
    ),
    NavigationDestination(
      icon: Icon(Icons.more_horiz),
      selectedIcon: Icon(Icons.more_horiz),
      label: 'More',
    ),
  ];

  void _openAddTransactionModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const TransactionFormScreen(),
    );
  }

  Widget? _buildFloatingActionButton(BuildContext context) {
    // Only display global "New Entry" on Transactions tab (2).
    // Dashboard (0) does not show the New Entry button per user preference.
    // Budgets (3) and Investments (4) manage their own specialized FABs ('New Budget', 'Add Investment').
    // Other tabs have dedicated inline/appbar actions.
    if (_selectedIndex == 2) {
      return FloatingActionButton.extended(
        onPressed: () => _openAddTransactionModal(context),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.add_rounded, size: 24),
        label: const Text(
          'New Entry',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDesktop = MediaQuery.of(context).size.width >= 900;

    return Scaffold(
      floatingActionButton: _buildFloatingActionButton(context),
      body: isDesktop ? _buildDesktopLayout(isDark) : _screens[_selectedIndex],
      bottomNavigationBar: isDesktop
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex > 4 ? 4 : _selectedIndex,
              onDestinationSelected: (index) {
                if (index == 4) {
                  _showMoreMenu(context);
                } else {
                  setState(() => _selectedIndex = index);
                }
              },
              destinations: _navDestinations,
            ),
    );
  }

  Widget _buildDesktopLayout(bool isDark) {
    final navRailDestinations = const [
      NavigationRailDestination(
        icon: Icon(Icons.dashboard_outlined),
        selectedIcon: Icon(Icons.dashboard),
        label: Text('Dashboard'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.account_balance_wallet_outlined),
        selectedIcon: Icon(Icons.account_balance_wallet),
        label: Text('Accounts'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.receipt_long_outlined),
        selectedIcon: Icon(Icons.receipt_long),
        label: Text('Transactions'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.pie_chart_outline),
        selectedIcon: Icon(Icons.pie_chart),
        label: Text('Budgets'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.trending_up_rounded),
        selectedIcon: Icon(Icons.trending_up),
        label: Text('Investments'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.schedule_outlined),
        selectedIcon: Icon(Icons.schedule),
        label: Text('Recurring'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.handshake_outlined),
        selectedIcon: Icon(Icons.handshake),
        label: Text('Loans & Debt'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.flag_outlined),
        selectedIcon: Icon(Icons.flag),
        label: Text('Goals'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.insights_outlined),
        selectedIcon: Icon(Icons.insights),
        label: Text('Reports'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.settings_outlined),
        selectedIcon: Icon(Icons.settings),
        label: Text('Settings'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.category_outlined),
        selectedIcon: Icon(Icons.category),
        label: Text('Categories'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.notifications_outlined),
        selectedIcon: Icon(Icons.notifications),
        label: Text('Notifications'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.backup_outlined),
        selectedIcon: Icon(Icons.backup),
        label: Text('Backup & Restore'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.attach_file_outlined),
        selectedIcon: Icon(Icons.attach_file),
        label: Text('Attachments'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.sync_outlined),
        selectedIcon: Icon(Icons.sync),
        label: Text('Sync Status'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.sticky_note_2_outlined),
        selectedIcon: Icon(Icons.sticky_note_2),
        label: Text('Financial Notes'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.calendar_month_outlined),
        selectedIcon: Icon(Icons.calendar_month),
        label: Text('Financial Calendar'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.trending_down_outlined),
        selectedIcon: Icon(Icons.trending_down),
        label: Text('Debt Planner'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.receipt_long_outlined),
        selectedIcon: Icon(Icons.receipt_long),
        label: Text('Tax Planning'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home),
        label: Text('Household'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.rule_outlined),
        selectedIcon: Icon(Icons.rule),
        label: Text('Automation Rules'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.support_agent_outlined),
        selectedIcon: Icon(Icons.support_agent),
        label: Text('Support & Diagnostics'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.document_scanner_outlined),
        selectedIcon: Icon(Icons.document_scanner),
        label: Text('Receipt OCR'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.smart_toy_outlined),
        selectedIcon: Icon(Icons.smart_toy),
        label: Text('AI Assistant'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.currency_exchange_outlined),
        selectedIcon: Icon(Icons.currency_exchange),
        label: Text('Multi-Currency'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.subscriptions_outlined),
        selectedIcon: Icon(Icons.subscriptions),
        label: Text('Commitments'),
      ),
      NavigationRailDestination(
        icon: Icon(Icons.support_agent_outlined),
        selectedIcon: Icon(Icons.support_agent),
        label: Text('Support'),
      ),
    ];

    final authState = ref.watch(authProvider);
    final user = authState.user;

    return Row(
      children: [
        LayoutBuilder(
          builder: (context, constraint) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraint.maxHeight),
                child: IntrinsicHeight(
                  child: NavigationRail(
                    selectedIndex: _selectedIndex,
                    onDestinationSelected: (index) =>
                        setState(() => _selectedIndex = index),
                    labelType: NavigationRailLabelType.all,
                    backgroundColor: isDark
                        ? AppColors.darkSurface
                        : AppColors.lightSurface,
                    leading: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16.0),
                      child: AppLogo(
                        size: 42,
                        borderRadius: 12,
                        showShadow: true,
                      ),
                    ),
                    trailing: Padding(
                      padding: const EdgeInsets.only(top: 16, bottom: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Tooltip(
                            message:
                                '${user?.fullName ?? user?.username ?? "User"} (${user?.email ?? ""})',
                            child: CircleAvatar(
                              radius: 16,
                              backgroundColor: AppColors.primary.withOpacity(
                                0.2,
                              ),
                              child: Text(
                                (user?.fullName.isNotEmpty == true
                                        ? user!.fullName[0]
                                        : (user?.username.isNotEmpty == true
                                              ? user!.username[0]
                                              : 'U'))
                                    .toUpperCase(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primary,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          IconButton(
                            tooltip: 'Log Out',
                            icon: const Icon(Icons.logout_rounded, size: 20),
                            onPressed: () => _confirmLogout(context),
                          ),
                        ],
                      ),
                    ),
                    destinations: navRailDestinations,
                  ),
                ),
              ),
            );
          },
        ),
        const VerticalDivider(thickness: 1, width: 1),
        Expanded(child: _screens[_selectedIndex]),
      ],
    );
  }

  void _confirmLogout(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            AppLogo(size: 28, borderRadius: 7, showShadow: true),
            SizedBox(width: 10),
            Text('Sign Out'),
          ],
        ),
        content: const Text(
          'Are you sure you want to log out? Your financial records remain encrypted and safely stored in your local SQLite vault.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(authProvider.notifier).logout();
            },
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }

  void _showMoreMenu(BuildContext context) {
    final user = ref.read(authProvider).user;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(
                  children: [
                    AppLogo(size: 38, borderRadius: 10),
                    SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Personal Finance',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          'Manage Better. Save Smarter.',
                          style: TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (user != null)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primary.withOpacity(0.2),
                    child: Text(
                      (user.fullName.isNotEmpty
                              ? user.fullName[0]
                              : user.username[0])
                          .toUpperCase(),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  title: Text(
                    user.fullName.isNotEmpty ? user.fullName : user.username,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    user.email,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              if (user != null) const Divider(),
              ListTile(
                leading: const Icon(
                  Icons.trending_up_rounded,
                  color: AppColors.investment,
                ),
                title: const Text('Investments & Portfolios'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 4);
                },
              ),
              ListTile(
                leading: const Icon(Icons.schedule, color: AppColors.primary),
                title: const Text('Recurring Transactions'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 5);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.handshake,
                  color: AppColors.liability,
                ),
                title: const Text('Loans & Debts'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 6);
                },
              ),
              ListTile(
                leading: const Icon(Icons.flag, color: AppColors.goal),
                title: const Text('Financial Goals'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 7);
                },
              ),
              ListTile(
                leading: const Icon(Icons.insights, color: AppColors.asset),
                title: const Text('Reports & Analytics'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 8);
                },
              ),
              ListTile(
                leading: const Icon(Icons.settings),
                title: const Text('Settings & Backup'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 9);
                },
              ),
              ListTile(
                leading: const Icon(Icons.category_outlined),
                title: const Text('Categories'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 10);
                },
              ),
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: const Text('Notifications & Alerts'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 11);
                },
              ),
              ListTile(
                leading: const Icon(Icons.backup_outlined),
                title: const Text('Backup & Restore'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 12);
                },
              ),
              ListTile(
                leading: const Icon(Icons.attach_file_outlined),
                title: const Text('Attachments & Receipts'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 13);
                },
              ),
              ListTile(
                leading: const Icon(Icons.sync_outlined),
                title: const Text('Synchronization Status'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 14);
                },
              ),
              ListTile(
                leading: const Icon(Icons.sticky_note_2_outlined),
                title: const Text('Financial Notes'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 15);
                },
              ),
              ListTile(
                leading: const Icon(Icons.calendar_month_outlined),
                title: const Text('Financial Calendar'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 16);
                },
              ),
              ListTile(
                leading: const Icon(Icons.trending_down_outlined),
                title: const Text('Debt Optimization Planner'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 17);
                },
              ),
              ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: const Text('Tax Planning & Reports'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 18);
                },
              ),
              ListTile(
                leading: const Icon(Icons.home_outlined),
                title: const Text('Household Finance'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 19);
                },
              ),
              ListTile(
                leading: const Icon(Icons.rule_outlined),
                title: const Text('Automation & Rules'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 20);
                },
              ),
              ListTile(
                leading: const Icon(Icons.support_agent_outlined),
                title: const Text('Support & Diagnostics'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 21);
                },
              ),
              ListTile(
                leading: const Icon(Icons.document_scanner_outlined),
                title: const Text('Receipt OCR & Extraction'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 22);
                },
              ),
              ListTile(
                leading: const Icon(Icons.smart_toy_outlined),
                title: const Text('AI Financial Assistant'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 23);
                },
              ),
              ListTile(
                leading: const Icon(Icons.currency_exchange_outlined),
                title: const Text('Multi-Currency'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 24);
                },
              ),
              ListTile(
                leading: const Icon(Icons.subscriptions_outlined),
                title: const Text('Subscriptions & Commitments'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 25);
                },
              ),
              ListTile(
                leading: const Icon(Icons.support_agent_outlined),
                title: const Text('Support & Diagnostics'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedIndex = 26);
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(
                  Icons.logout_rounded,
                  color: AppColors.error,
                ),
                title: const Text(
                  'Log Out',
                  style: TextStyle(
                    color: AppColors.error,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmLogout(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
