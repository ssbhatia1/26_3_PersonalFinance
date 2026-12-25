import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import '../../data/models/user.dart';
import '../../data/repositories/auth_repository.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../budgets/presentation/providers/budget_provider.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../financial_goals/presentation/providers/goal_provider.dart';
import '../../../investments/presentation/providers/investment_provider.dart';
import '../../../loans/presentation/providers/loan_provider.dart';
import '../../../recurring_transactions/presentation/providers/recurring_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';

class AuthState {
  final User? user;
  final bool isLoading;
  final bool isInitializing;
  final String? error;
  final String? infoMessage;
  final String? lastResetCode;

  const AuthState({
    this.user,
    this.isLoading = false,
    this.isInitializing = false,
    this.error,
    this.infoMessage,
    this.lastResetCode,
  });

  bool get isAuthenticated => user != null;

  AuthState copyWith({
    User? user,
    bool clearUser = false,
    bool? isLoading,
    bool? isInitializing,
    String? error,
    bool clearError = false,
    String? infoMessage,
    bool clearInfo = false,
    String? lastResetCode,
    bool clearResetCode = false,
  }) {
    return AuthState(
      user: clearUser ? null : (user ?? this.user),
      isLoading: isLoading ?? this.isLoading,
      isInitializing: isInitializing ?? this.isInitializing,
      error: clearError ? null : (error ?? this.error),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
      lastResetCode: clearResetCode
          ? null
          : (lastResetCode ?? this.lastResetCode),
    );
  }
}

class AuthNotifier extends Notifier<AuthState> {
  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    Future.microtask(initAuth);
    return const AuthState(isInitializing: true);
  }

  Future<void> initAuth() async {
    try {
      final user = await _repository.restoreSession();
      if (!ref.mounted) return;
      state = state.copyWith(
        user: user,
        clearUser: user == null,
        isInitializing: false,
      );
      if (user != null) {
        _syncUserFinancialData(user);
      }
    } catch (error, stackTrace) {
      if (!ref.mounted) return;
      debugPrint('Failed to restore local session: $error\n$stackTrace');
      state = state.copyWith(
        clearUser: true,
        isInitializing: false,
        error: 'Unable to restore the saved session. Please sign in again.',
      );
      _resetFinancialData();
    }
  }

  Future<bool> login({
    required String usernameOrEmail,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      final user = await _repository.login(
        usernameOrEmail: usernameOrEmail,
        password: password,
      );
      state = state.copyWith(user: user, isLoading: false);
      _syncUserFinancialData(user);
      return true;
    } catch (e) {
      final msg = e.toString().replaceAll('Exception: ', '');
      state = state.copyWith(isLoading: false, error: msg);
      return false;
    }
  }

  Future<bool> register({
    required String email,
    required String username,
    required String password,
    required String fullName,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      final user = await _repository.register(
        email: email,
        username: username,
        password: password,
        fullName: fullName,
      );
      state = state.copyWith(
        user: user,
        isLoading: false,
        infoMessage: 'Welcome, ${user.fullName}!',
      );
      _syncUserFinancialData(user);
      return true;
    } catch (e) {
      final msg = e.toString().replaceAll('Exception: ', '');
      state = state.copyWith(isLoading: false, error: msg);
      return false;
    }
  }

  Future<bool> requestPasswordReset(String email) async {
    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      final code = await _repository.requestPasswordReset(email);
      state = state.copyWith(
        isLoading: false,
        lastResetCode: code,
        infoMessage: 'Your reset code is: $code',
      );
      return true;
    } catch (e) {
      final msg = e.toString().replaceAll('Exception: ', '');
      state = state.copyWith(isLoading: false, error: msg);
      return false;
    }
  }

  Future<bool> resetPassword({
    required String email,
    required String token,
    required String newPassword,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      await _repository.resetPassword(
        email: email,
        token: token,
        newPassword: newPassword,
      );
      state = state.copyWith(
        isLoading: false,
        clearResetCode: true,
        infoMessage:
            'Password reset successfully! You can now sign in with your new password.',
      );
      return true;
    } catch (e) {
      final msg = e.toString().replaceAll('Exception: ', '');
      state = state.copyWith(isLoading: false, error: msg);
      return false;
    }
  }

  Future<bool> updateProfile({
    required String fullName,
    required String email,
    required String username,
  }) async {
    final user = state.user;
    if (user == null) return false;

    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      final updated = await _repository.updateProfile(
        userId: user.id,
        fullName: fullName,
        email: email,
        username: username,
      );
      state = state.copyWith(
        user: updated,
        isLoading: false,
        infoMessage: 'Profile updated successfully.',
      );
      return true;
    } catch (e) {
      final msg = e.toString().replaceAll('Exception: ', '');
      state = state.copyWith(isLoading: false, error: msg);
      return false;
    }
  }

  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = state.user;
    if (user == null) return false;

    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      final updated = await _repository.changePassword(
        userId: user.id,
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      state = state.copyWith(
        user: updated,
        isLoading: false,
        infoMessage: 'Password changed successfully.',
      );
      return true;
    } catch (e) {
      final msg = e.toString().replaceAll('Exception: ', '');
      state = state.copyWith(isLoading: false, error: msg);
      return false;
    }
  }

  /// Reconciles local login state after the linked backend confirmed a change.
  Future<bool> storePasswordAfterBackendConfirmation(String newPassword) async {
    final user = state.user;
    if (user == null) return false;

    state = state.copyWith(isLoading: true, clearError: true, clearInfo: true);
    try {
      final updated = await _repository.storePasswordAfterBackendConfirmation(
        userId: user.id,
        newPassword: newPassword,
      );
      state = state.copyWith(
        user: updated,
        isLoading: false,
        infoMessage: 'Password changed successfully.',
      );
      return true;
    } catch (e) {
      final msg = e.toString().replaceAll('Exception: ', '');
      state = state.copyWith(isLoading: false, error: msg);
      return false;
    }
  }

  Future<bool> verifyCurrentPassword(String password) async {
    final user = state.user;
    if (user == null) return false;
    return _repository.verifyCurrentPassword(
      userId: user.id,
      password: password,
    );
  }

  Future<void> logout() async {
    state = state.copyWith(isLoading: true);
    String? logoutError;
    try {
      await _repository.logout();
    } catch (error, stackTrace) {
      debugPrint('Failed to clear local session storage: $error\n$stackTrace');
      logoutError =
          'You have been signed out, but secure session cleanup failed.';
    } finally {
      state = AuthState(isInitializing: false, error: logoutError);
      _resetFinancialData();
    }
  }

  void _syncUserFinancialData(User? user) {
    if (user == null) {
      _resetFinancialData();
      return;
    }
    // Feature providers load lazily when their screens are mounted and read
    // the authenticated user from authProvider. Starting every repository
    // load here duplicated provider build() work during app startup, causing
    // concurrent SQLite operations and unnecessary database contention.
    // Keep this method as the single user/non-user transition hook; the
    // providers now own their lifecycle and user scoping.
  }

  void _resetFinancialData() {
    try {
      ref.read(accountProvider.notifier).reset();
    } catch (_) {}
    try {
      ref.read(transactionProvider.notifier).reset();
    } catch (_) {}
    try {
      ref.read(recurringProvider.notifier).reset();
    } catch (_) {}
    try {
      ref.read(budgetProvider.notifier).reset();
    } catch (_) {}
    try {
      ref.read(loanProvider.notifier).reset();
    } catch (_) {}
    try {
      ref.read(goalProvider.notifier).reset();
    } catch (_) {}
    try {
      ref.read(investmentProvider.notifier).reset();
    } catch (_) {}
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void clearInfo() {
    state = state.copyWith(clearInfo: true);
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);
