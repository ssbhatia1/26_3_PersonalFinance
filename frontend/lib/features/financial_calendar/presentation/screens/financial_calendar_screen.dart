import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../data/models/financial_calendar_event.dart';
import '../providers/financial_calendar_provider.dart';

class FinancialCalendarScreen extends ConsumerStatefulWidget {
  final DateTime? initialDate;

  const FinancialCalendarScreen({super.key, this.initialDate});

  @override
  ConsumerState<FinancialCalendarScreen> createState() =>
      _FinancialCalendarScreenState();
}

class _FinancialCalendarScreenState
    extends ConsumerState<FinancialCalendarScreen> {
  late DateTime _visibleMonth;
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    final initialDate = widget.initialDate ?? DateTime.now();
    _visibleMonth = DateTime(initialDate.year, initialDate.month);
    _selectedDate = initialDate;
  }

  void _moveMonth(int offset) {
    setState(() {
      _visibleMonth = DateTime(
        _visibleMonth.year,
        _visibleMonth.month + offset,
      );
      _selectedDate = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    });
  }

  List<FinancialCalendarEvent> _eventsForDate(
    List<FinancialCalendarEvent> events,
    DateTime date,
  ) {
    return events
        .where(
          (event) =>
              event.date.year == date.year &&
              event.date.month == date.month &&
              event.date.day == date.day,
        )
        .toList();
  }

  Widget _buildMonthGrid(List<FinancialCalendarEvent> events) {
    final firstDay = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    final leadingDays = firstDay.weekday - DateTime.monday;
    final dayCount = DateTime(
      _visibleMonth.year,
      _visibleMonth.month + 1,
      0,
    ).day;
    final cellCount = ((leadingDays + dayCount + 6) ~/ 7) * 7;

    return Column(
      children: [
        Row(
          children: [
            for (
              var weekday = DateTime.monday;
              weekday <= DateTime.sunday;
              weekday++
            )
              Expanded(
                child: Center(
                  child: Text(
                    DateFormat.E().format(DateTime(2024, 1, weekday)),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: cellCount,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisExtent: 44,
          ),
          itemBuilder: (context, index) {
            final day = index - leadingDays + 1;
            if (day < 1 || day > dayCount) return const SizedBox.shrink();
            final date = DateTime(_visibleMonth.year, _visibleMonth.month, day);
            final isSelected =
                date.year == _selectedDate.year &&
                date.month == _selectedDate.month &&
                date.day == _selectedDate.day;
            final hasEvents = _eventsForDate(events, date).isNotEmpty;
            return Padding(
              padding: const EdgeInsets.all(2),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => setState(() => _selectedDate = date),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$day',
                        style: TextStyle(
                          color: isSelected ? Colors.white : null,
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: hasEvents
                              ? (isSelected ? Colors.white : AppColors.primary)
                              : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildEventTile(FinancialCalendarEvent event) {
    final icon = switch (event.type) {
      FinancialCalendarEventType.transaction => Icons.receipt_long_outlined,
      FinancialCalendarEventType.bill => Icons.event_note_outlined,
      FinancialCalendarEventType.loanRepayment => Icons.handshake_outlined,
    };
    final amount = event.currency.isEmpty
        ? event.amount.toStringAsFixed(2)
        : CurrencyFormatter.format(event.amount, symbol: event.currency);
    return Card(
      child: ListTile(
        leading: Icon(icon, color: AppColors.primary),
        title: Text(event.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${event.status} • ${DateFormat.jm().format(event.date)}'
          '${event.detail == null || event.detail!.isEmpty ? '' : ' • ${event.detail}'}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(
          amount,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final eventsAsync = ref.watch(financialCalendarEventsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Financial Calendar')),
      body: eventsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            Center(child: Text('Could not load calendar events: $error')),
        data: (events) {
          final selectedEvents = _eventsForDate(events, _selectedDate);
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous month',
                      onPressed: () => _moveMonth(-1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          DateFormat.yMMMM().format(_visibleMonth),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next month',
                      onPressed: () => _moveMonth(1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                    TextButton(
                      onPressed: () {
                        final today = DateTime.now();
                        setState(() {
                          _visibleMonth = DateTime(today.year, today.month);
                          _selectedDate = today;
                        });
                      },
                      child: const Text('Today'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: _buildMonthGrid(events),
              ),
              const Divider(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    DateFormat.yMMMMd().format(_selectedDate),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: selectedEvents.isEmpty
                    ? const Center(
                        child: Text('No financial activity on this date.'),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                        itemCount: selectedEvents.length,
                        itemBuilder: (context, index) =>
                            _buildEventTile(selectedEvents[index]),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
