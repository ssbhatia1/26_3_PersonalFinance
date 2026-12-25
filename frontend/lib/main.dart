import 'package:cryptography_flutter/cryptography_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/app.dart';
import 'core/database/app_database.dart';

export 'app/app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterCryptography.enable();

  // Initialize SQLite database before rendering the application.
  await AppDatabase.instance.database;

  runApp(
    const ProviderScope(
      child: PersonalFinanceApp(),
    ),
  );
}
