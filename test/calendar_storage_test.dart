import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medimanager/data/app_database.dart';
import 'package:medimanager/data/backup_repository.dart';
import 'package:medimanager/data/intake_repository.dart';
import 'package:medimanager/data/medication_repository.dart';
import 'package:medimanager/domain/local_date.dart';
import 'package:medimanager/domain/medication.dart';

void main() {
  final friday = LocalDate.fromDateTime(DateTime(2026, 3, 27));

  test(
    'calendar range matches day queries, with separate slots and versions',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      var now = DateTime(2026, 3, 27, 12);
      final medications = MedicationRepository(db, now: () => now);
      final intakes = IntakeRepository(db, now: () => now);
      final id = await medications.createMedication(
        name: 'Vitamin D',
        dosage: '1',
      );
      final morning = await medications.saveSchedule(
        medicationId: id,
        recurrence: const Recurrence.daily(),
        minutesAfterMidnight: 480,
        startsOn: friday,
        endsBefore: null,
      );
      final evening = await medications.saveSchedule(
        medicationId: id,
        recurrence: Recurrence.weekly({DateTime.friday}),
        minutesAfterMidnight: 1080,
        startsOn: friday,
        endsBefore: null,
      );
      await medications.saveSchedule(
        medicationId: id,
        recurrence: const Recurrence.daily(),
        minutesAfterMidnight: null,
        startsOn: friday.plusDays(2),
        endsBefore: friday.plusDays(3),
      );
      await intakes.confirm((scheduleId: morning, scheduledDate: friday));
      await medications.saveSchedule(
        medicationId: id,
        replacesScheduleId: morning,
        recurrence: const Recurrence.daily(),
        minutesAfterMidnight: 540,
        startsOn: friday.plusDays(1),
        endsBefore: null,
      );
      await medications.updateMedication(id, name: 'New name', dosage: '2');
      final end = friday.plusDays(42);
      final range = await medications.watchIntakes(friday, end).first;
      for (var date = friday; date.isBefore(end); date = date.plusDays(1)) {
        final daily = await medications.watchDailyIntakes(date).first;
        final fromRange = range
            .where((e) => e.intake.scheduledDate == date)
            .toList();
        Object state(DailyIntake entry) => (
          entry.intake,
          entry.details.name,
          entry.details.dosage,
          entry.schedule.minutesAfterMidnight,
          entry.latestEvent?.id,
        );
        expect(fromRange.map(state), daily.map(state));
      }
      final old = range.where((e) => e.intake.scheduledDate == friday).toList();
      expect(old.map((e) => e.details.name).toSet(), {'Vitamin D'});
      expect(
        old
            .singleWhere((e) => e.schedule.id == morning)
            .latestEvent
            ?.isConfirmation,
        isTrue,
      );
      expect(
        old.singleWhere((e) => e.schedule.id == evening).latestEvent,
        isNull,
      );
      final next = range
          .where((e) => e.intake.scheduledDate == friday.plusDays(1))
          .single;
      expect(next.details.name, 'New name');
      expect(next.schedule.minutesAfterMidnight, 540);
      expect(next.latestEvent, isNull);
      now = DateTime(2026, 3, 30);
      await medications.setActive(id, false);
      final historical = await medications
          .watchIntakes(friday, friday.plusDays(3))
          .first;
      expect(
        historical.where((e) => e.intake.scheduledDate == friday).length,
        2,
      );
    },
  );

  test(
    'one-off slots occur only on their selected date and remain independent',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final medications = MedicationRepository(
        db,
        now: () => DateTime(2026, 3, 27),
      );
      final intakes = IntakeRepository(
        db,
        now: () => DateTime(2026, 3, 27, 12),
      );
      final id = await medications.createMedication(name: 'Occasional');
      for (final minute in [480, 1200]) {
        await medications.saveSchedule(
          medicationId: id,
          recurrence: const Recurrence.daily(),
          minutesAfterMidnight: minute,
          startsOn: friday,
          endsBefore: friday.plusDays(1),
        );
      }
      final rows = await medications
          .watchIntakes(friday.plusDays(-1), friday.plusDays(7))
          .first;
      expect(rows, hasLength(2));
      expect(
        rows.every(
          (e) => e.intake.scheduledDate == friday && e.schedule.isOneOff,
        ),
        isTrue,
      );
      await intakes.confirm(rows.first.intake);
      final current = await medications.watchDailyIntakes(friday).first;
      expect(current.first.latestEvent?.isConfirmation, isTrue);
      expect(current.last.latestEvent, isNull);
    },
  );

  test(
    'occasional intake, undo and backup survive database reopening',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'medimanager-calendar-',
      );
      final file = File('${directory.path}/records.sqlite');
      var db = AppDatabase(NativeDatabase(file));
      addTearDown(() async {
        await db.close();
        await file.delete();
        await directory.delete();
      });
      final clock = DateTime(2026, 3, 30, 10, 15);
      final medications = MedicationRepository(db, now: () => clock);
      final intakes = IntakeRepository(db, now: () => clock);
      final id = await medications.createMedication(name: 'Occasional');
      final intake = await intakes.recordUnscheduled(
        medicationId: id,
        date: friday,
        minutesAfterMidnight: 1095,
      );
      final original = (await intakes.historyFor(intake)).single;
      expect(original.recordedAt, clock.toUtc());
      expect(original.reportedIntakeAt, DateTime(2026, 3, 27, 18, 15).toUtc());
      expect(original.isRetrospective, isTrue);
      await intakes.correct(intake, expectedConfirmationId: original.id);
      await intakes.confirm(intake);
      final backup = await BackupRepository(db).export();
      await db.close();
      db = AppDatabase(NativeDatabase(file));
      final restored = AppDatabase(NativeDatabase.memory());
      addTearDown(restored.close);
      final backups = BackupRepository(restored);
      await backups.restore(backups.inspect(backup));
      for (final database in [db, restored]) {
        final history = await IntakeRepository(database).historyFor(intake);
        expect(history, hasLength(3));
        expect(history.first.reportedIntakeAt, original.reportedIntakeAt);
        final rows = await MedicationRepository(database)
            .watchDailyIntakes(friday)
            .first;
        expect(rows.single.latestEvent?.isConfirmation, isTrue);
        expect(rows.single.schedule.isOneOff, isTrue);
      }
    },
  );

  test(
    'a failed occasional confirmation rolls back its single-date plan',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final clock = DateTime(2026, 3, 27, 12);
      final medications = MedicationRepository(db, now: () => clock);
      final intakes = IntakeRepository(db, now: () => clock);
      final id = await medications.createMedication(name: 'Occasional');
      await db.customStatement(
        '''CREATE TRIGGER fail_event BEFORE INSERT ON intake_events
      BEGIN SELECT RAISE(ABORT, 'simulated write failure'); END''',
      );
      await expectLater(
        intakes.recordUnscheduled(medicationId: id, date: friday),
        throwsA(isA<Exception>()),
      );
      expect(await medications.watchSchedules(id).first, isEmpty);
      await expectLater(
        intakes.recordUnscheduled(medicationId: id, date: friday.plusDays(1)),
        throwsArgumentError,
      );
      expect(await medications.watchSchedules(id).first, isEmpty);
    },
  );
}
