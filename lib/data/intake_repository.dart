import 'package:drift/drift.dart';

import '../domain/intake_event.dart';
import '../domain/local_date.dart';
import '../domain/medication.dart';
import 'app_database.dart';

typedef MedicationIntakeEvent = ({
  IntakeEvent event,
  MedicationSchedule schedule,
  MedicationDetail details,
});

final class IntakeRepository {
  IntakeRepository(this._db, {this._now = DateTime.now});

  final AppDatabase _db;
  final DateTime Function() _now;

  Future<List<IntakeEvent>> historyFor(ScheduledIntake intake) =>
      (_eventsFor(intake)..orderBy([(row) => OrderingTerm.asc(row.id)])).get();

  Stream<List<MedicationIntakeEvent>> watchForMedication(int medicationId) {
    final events = _db.intakeEvents;
    final query = _historyQuery()
      ..where(_db.medicationSchedules.medicationId.equals(medicationId))
      ..orderBy([
        OrderingTerm.desc(events.scheduledDate),
        OrderingTerm.desc(events.id),
      ]);
    return query.watch().map(_readHistory);
  }

  Future<({LocalDate first, LocalDate last})?> historyPeriod() async {
    final events = _db.intakeEvents;
    final first = events.scheduledDate.min();
    final last = events.scheduledDate.max();
    final row = await (_db.selectOnly(
      events,
    )..addColumns([first, last])).getSingle();
    final start = row.read(first);
    final end = row.read(last);
    return start == null || end == null
        ? null
        : (
            first: LocalDate.fromEpochDay(start),
            last: LocalDate.fromEpochDay(end),
          );
  }

  /// Inclusive intake dates, including every confirmation and correction.
  Future<List<MedicationIntakeEvent>> history({
    required LocalDate first,
    required LocalDate last,
  }) async {
    if (last.isBefore(first)) throw ArgumentError('Invalid history period');
    final events = _db.intakeEvents;
    final query = _historyQuery()
      ..where(
        events.scheduledDate.isBetweenValues(first.epochDay, last.epochDay),
      )
      ..orderBy([
        OrderingTerm.asc(events.scheduledDate),
        OrderingTerm.asc(events.id),
      ]);
    return _readHistory(await query.get());
  }

  JoinedSelectStatement<HasResultSet, dynamic> _historyQuery() {
    final events = _db.intakeEvents;
    final schedules = _db.medicationSchedules;
    final details = _db.medicationDetails;
    return _db.select(events).join([
      innerJoin(schedules, schedules.id.equalsExp(events.scheduleId)),
      innerJoin(
        details,
        _db.detailsOn(schedules.medicationId, events.scheduledDate),
      ),
    ]);
  }

  List<MedicationIntakeEvent> _readHistory(List<TypedResult> rows) => [
    for (final row in rows)
      (
        event: row.readTable(_db.intakeEvents),
        schedule: row.readTable(_db.medicationSchedules),
        details: row.readTable(_db.medicationDetails),
      ),
  ];

  Future<int> confirm(ScheduledIntake intake, {DateTime? reportedIntakeAt}) =>
      _append(intake, IntakeEventKind.confirmation, reportedIntakeAt);

  Future<int> correct(ScheduledIntake intake, {int? expectedConfirmationId}) =>
      _append(intake, IntakeEventKind.correction, null, expectedConfirmationId);

  /// An explicit, unscheduled intake shares the ordinary confirmation history.
  /// Creating its single-date expectation and confirmation is atomic.
  Future<ScheduledIntake> recordUnscheduled({
    required int medicationId,
    required LocalDate date,
    int? minutesAfterMidnight,
  }) => _db.transaction(() async {
    final now = _now();
    if (LocalDate.fromDateTime(now.toLocal()).isBefore(date)) {
      throw ArgumentError('Cannot confirm a future intake');
    }
    final medication = await (_db.select(
      _db.medications,
    )..where((row) => row.id.equals(medicationId))).getSingle();
    if (!medication.isActive) throw StateError('Medication is inactive');
    DateTime? reportedAt;
    if (minutesAfterMidnight != null) {
      RangeError.checkValueInInterval(minutesAfterMidnight, 0, 1439);
      final day = date.calendarDate;
      reportedAt = DateTime(
        day.year,
        day.month,
        day.day,
        minutesAfterMidnight ~/ 60,
        minutesAfterMidnight % 60,
      );
      if (LocalDate.fromDateTime(reportedAt) != date ||
          reportedAt.hour * 60 + reportedAt.minute != minutesAfterMidnight) {
        throw ArgumentError('This local time does not exist');
      }
    }
    final id = await _db
        .into(_db.medicationSchedules)
        .insert(
          MedicationSchedulesCompanion.insert(
            medicationId: medicationId,
            recurrence: const Recurrence.daily(),
            minutesAfterMidnight: Value(minutesAfterMidnight),
            startsOn: date,
            endsBefore: Value(date.plusDays(1)),
          ),
        );
    final intake = (scheduleId: id, scheduledDate: date);
    await confirm(intake, reportedIntakeAt: reportedAt);
    return intake;
  });

  Future<int> _append(
    ScheduledIntake intake,
    IntakeEventKind kind,
    DateTime? reportedIntakeAt, [
    int? expectedConfirmationId,
  ]) => _db.transaction(() async {
    final now = _now();
    final recordedOn = LocalDate.fromDateTime(now.toLocal());
    final schedule = await (_db.select(
      _db.medicationSchedules,
    )..where((row) => row.id.equals(intake.scheduleId))).getSingleOrNull();
    if (schedule == null ||
        !schedule.occursOn(intake.scheduledDate) ||
        (kind == IntakeEventKind.confirmation &&
            recordedOn.isBefore(intake.scheduledDate))) {
      throw ArgumentError('The intake is not scheduled for this date');
    }
    final last =
        await (_eventsFor(intake)
              ..orderBy([(row) => OrderingTerm.desc(row.id)])
              ..limit(1))
            .getSingleOrNull();
    final isConfirmed = last?.isConfirmation ?? false;
    if (isConfirmed == (kind == IntakeEventKind.confirmation) ||
        (expectedConfirmationId != null &&
            last?.id != expectedConfirmationId)) {
      throw StateError(
        'The intake already has the requested confirmation state',
      );
    }

    return _db
        .into(_db.intakeEvents)
        .insert(
          IntakeEventsCompanion.insert(
            scheduleId: intake.scheduleId,
            scheduledDate: intake.scheduledDate,
            kind: kind,
            recordedAt: now.toUtc(),
            recordedOn: Value(recordedOn),
            reportedIntakeAt: Value(reportedIntakeAt?.toUtc()),
          ),
        );
  });

  SimpleSelectStatement<$IntakeEventsTable, IntakeEvent> _eventsFor(
    ScheduledIntake intake,
  ) => _db.select(_db.intakeEvents)
    ..where(
      (row) =>
          row.scheduleId.equals(intake.scheduleId) &
          row.scheduledDate.equals(intake.scheduledDate.epochDay),
    );
}
