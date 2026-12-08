import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/widgets/responsive_scaffold.dart';
import '../features/authentication/presentation/providers/auth_provider.dart';
import '../features/authentication/presentation/providers/onboarding_provider.dart';
import '../features/authentication/presentation/screens/auth_screen.dart';
import '../features/authentication/presentation/screens/splash_screen.dart';
import '../features/authentication/presentation/screens/tutorial_screen.dart';
import '../features/settings/presentation/providers/settings_provider.dart';
import 'theme/app_theme.dart';

class PersonalFinanceApp extends ConsumerWidget {
  final Duration minSplashDuration;

  const PersonalFinanceApp({
    super.key,
    this.minSplashDuration = const Duration(milliseconds: 2500),
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    return MaterialApp(
      title: 'Personal Finance Ledger',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: settings.themeMode,
      home: AppEntryGate(minSplashDuration: minSplashDuration),
    );
  }
}

class AppEntryGate extends ConsumerStatefulWidget {
  final Duration minSplashDuration;

  const AppEntryGate({
    super.key,
    this.minSplashDuration = const Duration(milliseconds: 2500),
  });

  @override
  ConsumerState<AppEntryGate> createState() => _AppEntryGateState();
}

class _AppEntryGateState extends ConsumerState<AppEntryGate> {
  bool _splashCompleted = false;

  @override
  Widget build(BuildContext context) {
    final onboardingState = ref.watch(onboardingProvider);
    final authState = ref.watch(authProvider);

    Widget currentScreen;
    if (!_splashCompleted) {
      currentScreen = SplashScreen(
        key: const ValueKey('splash_screen'),
        minDuration: widget.minSplashDuration,
        onFinished: () {
          if (mounted) {
            setState(() {
              _splashCompleted = true;
            });
          }
        },
      );
    } else if (!onboardingState.hasSeenTutorial) {
      currentScreen = const TutorialScreen(key: ValueKey('tutorial_screen'));
    } else if (!authState.isAuthenticated) {
      currentScreen = const AuthScreen(key: ValueKey('auth_screen'));
    } else {
      currentScreen = const ResponsiveScaffold(key: ValueKey('main_screen'));
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: currentScreen,
    );
  }
}
