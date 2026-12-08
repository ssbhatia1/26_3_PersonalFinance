import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/app.dart';
import 'core/database/app_database.dart';

export 'app/app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize SQLite database and clean any untokenized/sample data
  await AppDatabase.instance.database;
  await AppDatabase.instance.cleanUntokenizedData();

  runApp(
    const ProviderScope(
      child: PersonalFinanceApp(),
    ),
  );
}
