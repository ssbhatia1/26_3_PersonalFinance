import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/features/financial_calendar/data/models/financial_calendar_event.dart';
import 'package:personal_finance/features/financial_calendar/presentation/providers/financial_calendar_provider.dart';
import 'package:personal_finance/features/financial_calendar/presentation/screens/financial_calendar_screen.dart';

void main() {
  testWidgets('calendar navigates from December to January and shows events', (
    tester,
  ) async {
    final events = [
      FinancialCalendarEvent(
        id: 'transaction:new-year',
        title: 'New Year payment',
        date: DateTime(2027, 1, 1, 10),
        amount: 50,
        currency: 'USD',
        status: 'completed',
        type: FinancialCalendarEventType.transaction,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          financialCalendarEventsProvider.overrideWith((ref) async => events),
        ],
        child: MaterialApp(
          home: FinancialCalendarScreen(initialDate: DateTime(2026, 12, 31)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('December 2026'), findsOneWidget);
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();

    expect(find.text('January 2027'), findsOneWidget);
    expect(find.text('New Year payment'), findsOneWidget);
  });

  testWidgets('calendar reports provider failures instead of hiding them', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          financialCalendarEventsProvider.overrideWith(
            (ref) async => throw StateError('local database unavailable'),
          ),
        ],
        child: const MaterialApp(home: FinancialCalendarScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Could not load calendar events: Bad state: local database unavailable',
      ),
      findsOneWidget,
    );
  });
}
