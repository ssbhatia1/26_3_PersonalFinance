import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/notifications/local_notification_service.dart';
import 'package:personal_finance/features/settings/data/repositories/settings_repository.dart';
import 'package:personal_finance/features/settings/presentation/providers/reminder_provider.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';

class FakeNotificationDriver implements LocalNotificationDriver {
  bool permissionGranted = true;
  bool failSchedule = false;
  int permissionRequests = 0;
  int cancellations = 0;
  final scheduledTimes = <TimeOfDay>[];

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return permissionGranted;
  }

  @override
  Future<void> scheduleDailyReminder({
    required int hour,
    required int minute,
  }) async {
    if (failSchedule) throw StateError('simulated scheduling failure');
    scheduledTimes.add(TimeOfDay(hour: hour, minute: minute));
  }

  @override
  Future<void> cancelDailyReminder() async {
    cancellations++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDirectory;
  late AppDatabase database;
  late ProviderContainer container;
  late FakeNotificationDriver driver;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp(
      'reminder_provider_test_',
    );
    database = AppDatabase.atPath(
      p.join(tempDirectory.path, 'reminders.sqlite'),
    );
    driver = FakeNotificationDriver();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        localNotificationServiceProvider.overrideWithValue(
          LocalNotificationService.forTesting(driver),
        ),
      ],
    );
    await database.database;
    await container.read(reminderProvider.notifier).initReminder();
  });

  tearDown(() async {
    container.dispose();
    await database.close();
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  test(
    'enable persists only after permission and scheduling succeed',
    () async {
      driver.permissionGranted = false;
      await container.read(reminderProvider.notifier).toggleReminder(true);

      expect(container.read(reminderProvider).isEnabled, isFalse);
      expect(
        container.read(reminderProvider).errorMessage,
        contains('permission'),
      );
      expect(
        await SettingsRepository(
          database,
        ).getSetting('daily_reminder_enabled', defaultValue: 'false'),
        'false',
      );

      driver.permissionGranted = true;
      await container.read(reminderProvider.notifier).toggleReminder(true);
      expect(container.read(reminderProvider).isEnabled, isTrue);
      expect(
        await SettingsRepository(database).getSetting('daily_reminder_enabled'),
        'true',
      );
      expect(driver.scheduledTimes, [const TimeOfDay(hour: 20, minute: 0)]);
    },
  );

  test('time change reschedules and persists the new time', () async {
    await container.read(reminderProvider.notifier).toggleReminder(true);
    await container
        .read(reminderProvider.notifier)
        .setReminderTime(const TimeOfDay(hour: 7, minute: 45));

    expect(
      container.read(reminderProvider).reminderTime,
      const TimeOfDay(hour: 7, minute: 45),
    );
    expect(driver.scheduledTimes.last, const TimeOfDay(hour: 7, minute: 45));
    expect(
      await SettingsRepository(database).getSetting('daily_reminder_time'),
      '07:45',
    );
  });

  test('disable cancels the OS reminder and persists disabled state', () async {
    final notifier = container.read(reminderProvider.notifier);
    await notifier.toggleReminder(true);
    await notifier.toggleReminder(false);

    expect(container.read(reminderProvider).isEnabled, isFalse);
    expect(driver.cancellations, 1);
    expect(
      await SettingsRepository(
        database,
      ).getSetting('daily_reminder_enabled', defaultValue: 'false'),
      'false',
    );
  });

  test(
    'scheduling failure leaves persisted and visible reminder state unchanged',
    () async {
      driver.failSchedule = true;
      await container.read(reminderProvider.notifier).toggleReminder(true);

      expect(container.read(reminderProvider).isEnabled, isFalse);
      expect(
        container.read(reminderProvider).errorMessage,
        contains('simulated scheduling failure'),
      );
      expect(
        await SettingsRepository(
          database,
        ).getSetting('daily_reminder_enabled', defaultValue: 'false'),
        'false',
      );
    },
  );

  test('malformed persisted time safely loads the default', () async {
    await SettingsRepository(
      database,
    ).setSetting('daily_reminder_time', '99:85');
    await container.read(reminderProvider.notifier).initReminder();

    expect(
      container.read(reminderProvider).reminderTime,
      const TimeOfDay(hour: 20, minute: 0),
    );
  });

  test(
    'enabled reminder configuration restores after database reopen',
    () async {
      final notifier = container.read(reminderProvider.notifier);
      await notifier.toggleReminder(true);
      await notifier.setReminderTime(const TimeOfDay(hour: 6, minute: 30));

      container.dispose();
      await database.close();
      database = AppDatabase.atPath(
        p.join(tempDirectory.path, 'reminders.sqlite'),
      );
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          localNotificationServiceProvider.overrideWithValue(
            LocalNotificationService.forTesting(driver),
          ),
        ],
      );
      await container.read(reminderProvider.notifier).initReminder();

      expect(container.read(reminderProvider).isEnabled, isTrue);
      expect(
        container.read(reminderProvider).reminderTime,
        const TimeOfDay(hour: 6, minute: 30),
      );
    },
  );
}
