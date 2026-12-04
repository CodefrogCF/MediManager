import 'package:flutter/material.dart';

import '../data/android_reminders.dart';
import '../data/intake_repository.dart';
import '../data/intake_history_repository.dart';
import '../data/medication_repository.dart';

import '../domain/local_date.dart';
import 'labels.dart';
import 'intake_card.dart';
import 'intake_history_export.dart';

/// Both tabs render the same date-filtered occurrences and event state.
class IntakeDayPage extends StatefulWidget {
  const IntakeDayPage({
    required this.date,
    required this.today,
    required this.medications,
    required this.intakes,
    this.onDateSelected,
    this.reminders,
    this.onSettings,
    this.history,
    super.key,
  });

  final LocalDate date;
  final LocalDate today;
  final MedicationRepository medications;
  final IntakeRepository intakes;
  final ValueChanged<LocalDate>? onDateSelected;
  final AndroidReminders? reminders;
  final VoidCallback? onSettings;
  final IntakeHistoryRepository? history;

  @override
  State<IntakeDayPage> createState() => _IntakeDayPageState();
}

class _IntakeDayPageState extends State<IntakeDayPage> {
  static final _firstDate = LocalDate.fromDateTime(DateTime(1));
  late final _entries = widget.medications.watchDailyIntakes(widget.date);

  bool get _archive => widget.onDateSelected != null;

  Future<void> _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: widget.date.calendarDate,
      firstDate: _firstDate.calendarDate,
      lastDate: widget.today.calendarDate,
      currentDate: widget.today.calendarDate,
    );
    if (mounted && picked != null) {
      widget.onDateSelected!(LocalDate.fromDateTime(picked));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_archive ? context.l10n.archive : context.l10n.today),
      actions: [
        if (widget.history case final history? when _archive)
          IntakeHistoryExport(repository: history, today: widget.today),
        if (widget.onSettings != null)
          IconButton(
            tooltip: context.l10n.settings,
            onPressed: widget.onSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
      ],
    ),
    body: Column(
      children: [
        if (_archive)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: context.l10n.previousDay,
                  onPressed: _firstDate.isBefore(widget.date)
                      ? () => widget.onDateSelected!(widget.date.plusDays(-1))
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: _selectDate,
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(Labels.date(context, widget.date)),
                  ),
                ),
                IconButton(
                  tooltip: context.l10n.nextDay,
                  onPressed: widget.date.isBefore(widget.today)
                      ? () => widget.onDateSelected!(widget.date.plusDays(1))
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(Labels.date(context, widget.date)),
          ),
        Expanded(
          child: StreamBuilder(
            stream: _entries,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(child: Text(context.l10n.loadError));
              }
              final entries = snapshot.data;
              if (entries == null) {
                return const Center(child: CircularProgressIndicator());
              }
              if (entries.isEmpty) {
                return Center(
                  child: Text(
                    _archive ? context.l10n.emptyDate : context.l10n.emptyToday,
                  ),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  return IntakeCard(
                    key: ValueKey(entry.intake),
                    entry: entry,
                    intakes: widget.intakes,
                    reminders: widget.reminders,
                    retrospective: widget.date.isBefore(widget.today),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}
