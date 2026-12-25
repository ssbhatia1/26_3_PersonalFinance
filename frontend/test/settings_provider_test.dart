import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/features/settings/data/repositories/settings_repository.dart';
import 'package:personal_finance/features/settings/presentation/providers/settings_provider.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDirectory;
  late AppDatabase database;
  late ProviderContainer container;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp(
      'settings_provider_test_',
    );
    database = AppDatabase.atPath(
      p.join(tempDirectory.path, 'settings.sqlite'),
    );
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
    );
    await database.database;
  });

  tearDown(() async {
    container.dispose();
    await database.close();
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  test('loads defaults when supported settings are missing', () async {
    await database.database.then((db) => db.delete('settings'));

    await container.read(settingsProvider.notifier).loadSettings();

    final state = container.read(settingsProvider);
    expect(state.currency, '₹');
    expect(state.themeMode, ThemeMode.light);
    expect(state.dateFormat, 'dd/MM/yyyy');
    expect(state.decimalPrecision, 2);
    expect(state.autoBackupEnabled, isFalse);
  });

  test('malformed stored values safely fall back to defaults', () async {
    final repository = SettingsRepository(database);
    await repository.setSettings({
      'currency': 'not-a-supported-symbol',
      'theme_mode': 'darkish',
      'date_format': 'yyyy/unsafe',
      'decimal_precision': '2.5',
      'backup_retention_days': '1000',
      'hide_amounts': 'sometimes',
    });

    await container.read(settingsProvider.notifier).loadSettings();

    final state = container.read(settingsProvider);
    expect(state.currency, '₹');
    expect(state.themeMode, ThemeMode.system);
    expect(state.dateFormat, 'dd/MM/yyyy');
    expect(state.decimalPrecision, 2);
    expect(state.backupRetentionDays, 5);
    expect(state.hideAmounts, isFalse);
  });

  test(
    'theme changes update provider immediately and persist across reopen',
    () async {
      final notifier = container.read(settingsProvider.notifier);
      await notifier.loadSettings();
      await notifier.setThemeMode(ThemeMode.dark);

      expect(container.read(settingsProvider).themeMode, ThemeMode.dark);
      expect(
        await SettingsRepository(database).getSetting('theme_mode'),
        'dark',
      );

      container.dispose();
      await database.close();
      database = AppDatabase.atPath(
        p.join(tempDirectory.path, 'settings.sqlite'),
      );
      container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
      );
      await container.read(settingsProvider.notifier).loadSettings();
      expect(container.read(settingsProvider).themeMode, ThemeMode.dark);
    },
  );

  test(
    'currency display choice validates and persists without changing accounts',
    () async {
      final notifier = container.read(settingsProvider.notifier);
      await notifier.loadSettings();
      await notifier.setCurrency(r'$');

      expect(container.read(settingsProvider).currency, r'$');
      expect(await SettingsRepository(database).getSetting('currency'), r'$');
      await expectLater(notifier.setCurrency('BTC'), throwsArgumentError);
    },
  );

  test(
    'setSettings writes a group transactionally and can read it back',
    () async {
      final repository = SettingsRepository(database);
      await repository.setSettings({
        'theme_mode': 'system',
        'currency': '€',
        'daily_reminder_time': '07:45',
      });

      expect(await repository.getSetting('theme_mode'), 'system');
      expect(await repository.getSetting('currency'), '€');
      expect(await repository.getSetting('daily_reminder_time'), '07:45');
    },
  );
}
