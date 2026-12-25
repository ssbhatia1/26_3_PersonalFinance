import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/repositories/settings_repository.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../../core/notifications/local_notification_service.dart';

class ReminderState {
  final bool isEnabled;
  final TimeOfDay reminderTime;
  final bool hasBeenPrompted;
  final bool isInitializing;
  final bool isSaving;
  final String? errorMessage;

  const ReminderState({
    this.isEnabled = false,
    this.reminderTime = const TimeOfDay(hour: 20, minute: 0),
    this.hasBeenPrompted = false,
    this.isInitializing = true,
    this.isSaving = false,
    this.errorMessage,
  });

  ReminderState copyWith({
    bool? isEnabled,
    TimeOfDay? reminderTime,
    bool? hasBeenPrompted,
    bool? isInitializing,
    bool? isSaving,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ReminderState(
      isEnabled: isEnabled ?? this.isEnabled,
      reminderTime: reminderTime ?? this.reminderTime,
      hasBeenPrompted: hasBeenPrompted ?? this.hasBeenPrompted,
      isInitializing: isInitializing ?? this.isInitializing,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  String get timeFormatted {
    final hour = reminderTime.hourOfPeriod == 0
        ? 12
        : reminderTime.hourOfPeriod;
    final minute = reminderTime.minute.toString().padLeft(2, '0');
    final period = reminderTime.period == DayPeriod.am ? 'AM' : 'PM';
    return '$hour:$minute $period';
  }

  String get timeString {
    final h = reminderTime.hour.toString().padLeft(2, '0');
    final m = reminderTime.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}

class ReminderNotifier extends Notifier<ReminderState> {
  static const String keyEnabled = 'daily_reminder_enabled';
  static const String keyTime = 'daily_reminder_time';
  static const String keyPrompted = 'daily_reminder_prompted';

  SettingsRepository get _settingsRepo => ref.read(settingsRepositoryProvider);
  LocalNotificationService get _notifications =>
      ref.read(localNotificationServiceProvider);

  @override
  ReminderState build() {
    Future.microtask(initReminder);
    return const ReminderState(isInitializing: true);
  }

  Future<void> initReminder() async {
    try {
      final enabledStr = await _settingsRepo.getSetting(
        keyEnabled,
        defaultValue: 'false',
      );
      final timeStr = await _settingsRepo.getSetting(
        keyTime,
        defaultValue: '20:00',
      );
      final promptedStr = await _settingsRepo.getSetting(
        keyPrompted,
        defaultValue: 'false',
      );

      TimeOfDay parsedTime = const TimeOfDay(hour: 20, minute: 0);
      final parts = timeStr.split(':');
      if (parts.length == 2) {
        final h = int.tryParse(parts[0]) ?? 20;
        final m = int.tryParse(parts[1]) ?? 0;
        if (h >= 0 && h <= 23 && m >= 0 && m <= 59) {
          parsedTime = TimeOfDay(hour: h, minute: m);
        }
      }

      if (!ref.mounted) return;
      state = state.copyWith(
        isEnabled: enabledStr.trim().toLowerCase() == 'true',
        reminderTime: parsedTime,
        hasBeenPrompted: promptedStr.trim().toLowerCase() == 'true',
        isInitializing: false,
        clearError: true,
      );
    } catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isInitializing: false,
        errorMessage: 'Could not load reminder settings: $error',
      );
    }
  }

  Future<void> toggleReminder(bool enabled) async {
    if (state.isSaving || state.isInitializing) return;
    final previous = state;
    state = state.copyWith(isSaving: true, clearError: true);
    try {
      if (enabled) {
        final scheduled = await _notifications.scheduleDailyReminder(
          hour: previous.reminderTime.hour,
          minute: previous.reminderTime.minute,
        );
        if (!scheduled) {
          if (ref.mounted) {
            state = previous.copyWith(
              errorMessage: 'Notification permission was not granted.',
            );
          }
          return;
        }
      } else {
        await _notifications.cancelDailyReminder();
      }
      await _settingsRepo.setSetting(keyEnabled, enabled ? 'true' : 'false');
      if (!ref.mounted) return;
      state = previous.copyWith(
        isEnabled: enabled,
        isSaving: false,
        clearError: true,
      );
    } catch (error) {
      if (!ref.mounted) return;
      if (enabled) {
        try {
          await _notifications.cancelDailyReminder();
        } catch (_) {
          // Keep the original operation error; state remains disabled.
        }
      } else if (previous.isEnabled) {
        try {
          await _notifications.scheduleDailyReminder(
            hour: previous.reminderTime.hour,
            minute: previous.reminderTime.minute,
          );
        } catch (_) {
          // Keep the original operation error; state remains unchanged.
        }
      }
      state = previous.copyWith(
        errorMessage: 'Could not update the reminder: $error',
      );
    }
  }

  Future<void> setReminderTime(TimeOfDay time) async {
    if (state.isSaving || state.isInitializing) return;
    final previous = state;
    state = state.copyWith(isSaving: true, clearError: true);
    try {
      if (previous.isEnabled) {
        final scheduled = await _notifications.scheduleDailyReminder(
          hour: time.hour,
          minute: time.minute,
        );
        if (!scheduled) {
          if (ref.mounted) {
            state = previous.copyWith(
              errorMessage: 'Notification permission was not granted.',
            );
          }
          return;
        }
      }
      final h = time.hour.toString().padLeft(2, '0');
      final m = time.minute.toString().padLeft(2, '0');
      await _settingsRepo.setSetting(keyTime, '$h:$m');
      if (!ref.mounted) return;
      state = previous.copyWith(
        reminderTime: time,
        isSaving: false,
        clearError: true,
      );
    } catch (error) {
      if (!ref.mounted) return;
      if (previous.isEnabled) {
        try {
          await _notifications.scheduleDailyReminder(
            hour: previous.reminderTime.hour,
            minute: previous.reminderTime.minute,
          );
        } catch (_) {
          // Preserve the original scheduling/persistence failure for the UI.
        }
      }
      state = previous.copyWith(
        errorMessage: 'Could not update the reminder time: $error',
      );
    }
  }

  Future<void> setupFirstTimeReminder({
    required bool enabled,
    TimeOfDay? time,
  }) async {
    final finalTime = time ?? state.reminderTime;
    if (state.isSaving) return;
    state = state.copyWith(isSaving: true, clearError: true);
    try {
      var willEnable = enabled;
      if (enabled) {
        willEnable = await _notifications.scheduleDailyReminder(
          hour: finalTime.hour,
          minute: finalTime.minute,
        );
      } else {
        await _notifications.cancelDailyReminder();
      }
      final h = finalTime.hour.toString().padLeft(2, '0');
      final m = finalTime.minute.toString().padLeft(2, '0');
      await _settingsRepo.setSettings({
        keyEnabled: willEnable ? 'true' : 'false',
        keyTime: '$h:$m',
        keyPrompted: 'true',
      });
      if (!ref.mounted) return;
      state = state.copyWith(
        isEnabled: willEnable,
        reminderTime: finalTime,
        hasBeenPrompted: true,
        isSaving: false,
        errorMessage: enabled && !willEnable
            ? 'Notification permission was not granted.'
            : null,
        clearError: !(enabled && !willEnable),
      );
    } catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isSaving: false,
        errorMessage: 'Could not save reminder setup: $error',
      );
    }
  }
}

final localNotificationServiceProvider = Provider<LocalNotificationService>(
  (ref) => LocalNotificationService.instance,
);

final reminderProvider = NotifierProvider<ReminderNotifier, ReminderState>(
  ReminderNotifier.new,
);
