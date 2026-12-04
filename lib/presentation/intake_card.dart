import 'package:flutter/material.dart';

import '../data/android_reminders.dart';
import '../data/intake_repository.dart';
import '../data/medication_repository.dart';
import '../domain/intake_event.dart';
import '../domain/local_date.dart';
import 'labels.dart';

class IntakeCard extends StatefulWidget {
  const IntakeCard({
    required this.entry,
    required this.intakes,
    required this.retrospective,
    required this.reminders,
    this.allowConfirmation = true,
    super.key,
  });

  final DailyIntake entry;
  final IntakeRepository intakes;
  final bool retrospective;
  final AndroidReminders? reminders;
  final bool allowConfirmation;

  @override
  State<IntakeCard> createState() => IntakeCardState();
}

class IntakeCardState extends State<IntakeCard> {
  bool _saving = false;
  int _awaitingEvent = 0;

  bool get _busy =>
      _saving || (widget.entry.latestEvent?.id ?? 0) < _awaitingEvent;

  Future<void> _apply(IntakeEvent? confirmation) async {
    if (_busy || !widget.allowConfirmation) return;
    setState(() => _saving = true);
    try {
      final intake = widget.entry.intake;
      DateTime? reportedAt;
      if (confirmation == null && widget.retrospective) {
        final report = await showDialog<({DateTime? reportedAt})>(
          context: context,
          builder: (_) => _RetrospectiveDialog(date: intake.scheduledDate),
        );
        if (!mounted || report == null) return;
        reportedAt = report.reportedAt;
      }
      _awaitingEvent = confirmation == null
          ? await widget.intakes.confirm(intake, reportedIntakeAt: reportedAt)
          : await widget.intakes.correct(
              intake,
              expectedConfirmationId: confirmation.id,
            );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l10n.saveError)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showEvents() {
    final events = widget.intakes.historyFor(widget.entry.intake);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => FutureBuilder(
        future: events,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text(context.l10n.loadError));
          }
          final history = snapshot.data;
          if (history == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            children: [
              ListTile(title: Text(context.l10n.eventHistory)),
              for (final event in history.reversed)
                ListTile(
                  title: Text(
                    event.isConfirmation
                        ? context.l10n.confirmedStatus
                        : context.l10n.correctedStatus,
                  ),
                  subtitle: Text(_eventDetails(context, event).join('\n')),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _snooze(AndroidReminders reminders, int minutes) async {
    if (_busy) return;
    setState(() => _saving = true);
    try {
      final entry = widget.entry;
      final saved = await reminders.snooze(
        entry.intake,
        entry.latestEvent?.id ?? 0,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saved ? context.l10n.snoozed(minutes) : context.l10n.snoozeError,
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final latest = entry.latestEvent;
    final confirmation = latest?.isConfirmation == true ? latest : null;
    final dosage = entry.details.dosage;
    final minutes = entry.schedule.minutesAfterMidnight;
    final reminders = widget.reminders;
    final reminder = entry.reminder;
    final slot = Labels.slot(context, entry.schedule);
    Text action(String label) => Text(
      label,
      semanticsLabel: context.l10n.actionFor(label, entry.details.name, slot),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.details.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (dosage != null) Text(dosage),
            if (entry.schedule.label case final label?) Text(label),
            if (entry.schedule.isOneOff) Text(context.l10n.once),
            if (minutes != null) Text(Labels.scheduleTime(context, minutes)),
            const SizedBox(height: 8),
            Text(
              confirmation == null
                  ? context.l10n.unconfirmedStatus
                  : context.l10n.confirmedStatus,
            ),
            if (latest != null) ...[
              if (!latest.isConfirmation) Text(context.l10n.correctedStatus),
              for (final line in _eventDetails(context, latest)) Text(line),
            ],
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!widget.retrospective || confirmation == null)
                  FilledButton(
                    onPressed:
                        _busy ||
                            confirmation != null ||
                            !widget.allowConfirmation
                        ? null
                        : () => _apply(null),
                    child: action(
                      widget.retrospective
                          ? context.l10n.backfill
                          : context.l10n.taken,
                    ),
                  ),
                if (confirmation != null)
                  TextButton(
                    onPressed: _busy ? null : () => _apply(confirmation),
                    child: action(context.l10n.undo),
                  ),
                if (confirmation == null &&
                    widget.allowConfirmation &&
                    !widget.retrospective &&
                    entry.medication.isActive &&
                    reminder?.enabled == true &&
                    reminders != null)
                  ValueListenableBuilder(
                    valueListenable: reminders.permission,
                    builder: (context, allowed, _) => allowed
                        ? TextButton(
                            onPressed: _busy
                                ? null
                                : () => _snooze(
                                    reminders,
                                    reminder!.snoozeMinutes,
                                  ),
                            child: action(context.l10n.remindLater),
                          )
                        : const SizedBox.shrink(),
                  ),
                if (latest != null)
                  IconButton(
                    tooltip: context.l10n.eventHistory,
                    onPressed: _busy ? null : _showEvents,
                    icon: const Icon(Icons.history),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

List<String> _eventDetails(BuildContext context, IntakeEvent event) => [
  if (event.isConfirmation && event.isRetrospective) context.l10n.backfilled,
  context.l10n.recordedAt(Labels.timestamp(context, event.recordedAt)),
  if (event.reportedIntakeAt case final reported?)
    context.l10n.reportedAt(Labels.timestamp(context, reported)),
];

class _RetrospectiveDialog extends StatefulWidget {
  const _RetrospectiveDialog({required this.date});

  final LocalDate date;

  @override
  State<_RetrospectiveDialog> createState() => _RetrospectiveDialogState();
}

class _RetrospectiveDialogState extends State<_RetrospectiveDialog> {
  DateTime? _reportedAt;
  bool _invalidTime = false;

  Future<void> _pickTime() async {
    final reported = _reportedAt;
    final picked = await showTimePicker(
      context: context,
      initialTime: reported == null
          ? const TimeOfDay(hour: 12, minute: 0)
          : TimeOfDay.fromDateTime(reported),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (!mounted || picked == null) return;
    final date = widget.date.calendarDate;
    final timestamp = DateTime(
      date.year,
      date.month,
      date.day,
      picked.hour,
      picked.minute,
    );
    setState(() {
      _invalidTime =
          LocalDate.fromDateTime(timestamp) != widget.date ||
          timestamp.hour != picked.hour ||
          timestamp.minute != picked.minute;
      if (!_invalidTime) _reportedAt = timestamp;
    });
  }

  @override
  Widget build(BuildContext context) {
    final reported = _reportedAt;
    return AlertDialog(
      scrollable: true,
      title: Text(context.l10n.backfillTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.l10n.backfillDate(Labels.date(context, widget.date))),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.l10n.reportedTime),
            subtitle: Text(
              reported == null
                  ? context.l10n.noTime
                  : Labels.timeOfDay(context, TimeOfDay.fromDateTime(reported)),
            ),
            onTap: _pickTime,
            trailing: reported != null || _invalidTime
                ? IconButton(
                    tooltip: context.l10n.removeTime,
                    onPressed: () => setState(() {
                      _reportedAt = null;
                      _invalidTime = false;
                    }),
                    icon: const Icon(Icons.clear),
                  )
                : null,
          ),
          if (_invalidTime)
            Text(
              context.l10n.invalidReportedTime,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: _invalidTime
              ? null
              : () => Navigator.pop(context, (reportedAt: reported)),
          child: Text(context.l10n.backfill),
        ),
      ],
    );
  }
}
