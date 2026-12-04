import 'package:drift/drift.dart';

import '../domain/intake_event.dart';
import '../domain/local_date.dart';
import 'app_database.dart';
import 'intake_repository.dart';
import 'medication_repository.dart';

typedef IntakeHistoryRow = ({
  DailyIntake occurrence,
  IntakeEvent? event,
  IntakeEvent? confirmation,
  bool reversed,
});

extension IntakeHistoryRowTime on IntakeHistoryRow {
  DateTime? get reportedAt => confirmation?.reportedIntakeAt?.toLocal();

  DateTime? get confirmedAt =>
      confirmation?.recordedOn == occurrence.intake.scheduledDate
      ? confirmation?.recordedAt.toLocal()
      : null;

  bool get unconfirmedTimed =>
      (event == null || !event!.isConfirmation) &&
      occurrence.schedule.minutesAfterMidnight != null;
}

/// A consistent export snapshot, including expectations with no recorded action.
final class IntakeHistoryRepository {
  IntakeHistoryRepository(this._db);

  final AppDatabase _db;

  Future<({LocalDate first, LocalDate last})> period(LocalDate today) =>
      _db.transaction(() async {
        final starts = _db.medicationSchedules.startsOn.min();
        final row = await (_db.selectOnly(
          _db.medicationSchedules,
        )..addColumns([starts])).getSingle();
        final start = row.read(starts);
        final events = await IntakeRepository(_db).historyPeriod();
        final first = start == null ? today : LocalDate.fromEpochDay(start);
        final last = events?.last;
        return (
          first: first.isBefore(today) ? first : today,
          last: last != null && today.isBefore(last) ? last : today,
        );
      });

  Future<List<IntakeHistoryRow>> read({
    required LocalDate first,
    required LocalDate last,
  }) => _db.transaction(() async {
    if (last.isBefore(first)) throw ArgumentError('Invalid history period');
    final events = await IntakeRepository(_db)
        .history(first: first, last: last);
    final byIntake = <ScheduledIntake, List<IntakeEvent>>{};
    for (final entry in events) {
      final event = entry.event;
      final intake = (
        scheduleId: event.scheduleId,
        scheduledDate: event.scheduledDate,
      );
      byIntake.putIfAbsent(intake, () => []).add(event);
    }
    final medications = MedicationRepository(_db);
    final result = <IntakeHistoryRow>[];
    final end = last.plusDays(1);
    for (var start = first; start.isBefore(end); start = start.plusDays(42)) {
      final next = start.plusDays(42);
      final occurrences = await medications.getIntakes(
        start,
        next.isBefore(end) ? next : end,
      );
      for (final occurrence in occurrences) {
        final actions = byIntake[occurrence.intake] ?? [];
        if (actions.isEmpty) {
          result.add((
            occurrence: occurrence,
            event: null,
            confirmation: null,
            reversed: false,
          ));
        }
        IntakeEvent? confirmation;
        for (var index = 0; index < actions.length; index++) {
          final action = actions[index];
          if (action.isConfirmation) confirmation = action;
          result.add((
            occurrence: occurrence,
            event: action,
            confirmation: confirmation,
            reversed:
                action.isConfirmation &&
                index + 1 < actions.length &&
                !actions[index + 1].isConfirmation,
          ));
        }
      }
    }
    result.sort((a, b) {
      var order = a.occurrence.intake.scheduledDate.compareTo(
        b.occurrence.intake.scheduledDate,
      );
      if (order == 0) {
        order = (a.occurrence.schedule.minutesAfterMidnight ?? 1440).compareTo(
          b.occurrence.schedule.minutesAfterMidnight ?? 1440,
        );
      }
      if (order == 0) {
        order = a.occurrence.schedule.id.compareTo(b.occurrence.schedule.id);
      }
      if (order == 0) order = (a.event?.id ?? 0).compareTo(b.event?.id ?? 0);
      return order;
    });
    return result;
  });
}
