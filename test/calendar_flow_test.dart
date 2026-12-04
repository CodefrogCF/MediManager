import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'calendar_test_helpers.dart';

import 'package:medimanager/data/app_database.dart';
import 'package:medimanager/data/intake_repository.dart';
import 'package:medimanager/data/medication_repository.dart';
import 'package:medimanager/domain/local_date.dart';
import 'package:medimanager/main.dart';
import 'package:medimanager/presentation/medication_calendar.dart';

void main() {
  testWidgets(
    'calendar slot prefills a one-off plan and supports independent confirmation',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final clock = DateTime(2026, 3, 27, 12);
      final medications = MedicationRepository(db, now: () => clock);
      final intakes = IntakeRepository(db, now: () => clock);
      await tester.runAsync(
        () => medications.createMedication(name: 'Vitamin D'),
      );
      await tester.pumpWidget(
        MainApp(medications: medications, intakes: intakes),
      );
      await tester.pumpAndSettle();
      final today = medications.today;
      final slot = find.byKey(ValueKey(('calendar-slot', today, 9)));
      await _tap(tester, slot);
      expect(find.text('Medikament auswählen'), findsOneWidget);
      await _tap(tester, find.text('Vitamin D'));
      expect(find.text('Einmalig'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('09:00'),
        ),
        findsOneWidget,
      );
      await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));
      final rows = (await tester.runAsync(
        () => medications.watchDailyIntakes(today).first,
      ))!;
      expect(rows.single.schedule.minutesAfterMidnight, 540);
      expect(rows.single.schedule.isOneOff, isTrue);
      expect(rows.single.latestEvent, isNull);
      await scrollCalendarPage(tester);
      await _tap(tester, find.widgetWithText(FilledButton, 'Genommen'));
      expect(find.text('Bestätigt'), findsOneWidget);
      await _tap(tester, find.text('Rückgängig'));
      expect(find.text('Nicht bestätigt'), findsOneWidget);
      expect(
        await tester.runAsync(() => intakes.historyFor(rows.single.intake)),
        hasLength(2),
      );

      await scrollCalendarPage(tester, toTop: true);
      await _tap(tester, find.text('Monat'));
      expect(
        find.byKey(ValueKey(('calendar-month-day', today))),
        findsOneWidget,
      );
      await _tap(
        tester,
        find.byKey(ValueKey(('calendar-month-day', today.plusDays(1)))),
      );
      expect(
        find.text('Für diesen Tag sind keine Einnahmen geplant.'),
        findsOneWidget,
      );
      final futureRows = await tester.runAsync(
        () => medications.watchDailyIntakes(today.plusDays(1)).first,
      );
      expect(futureRows, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'an occasional intake needs an explicit Taken action and can be undone',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final clock = DateTime(2026, 3, 27, 12);
      final medications = MedicationRepository(db, now: () => clock);
      final intakes = IntakeRepository(db, now: () => clock);
      final id = await tester.runAsync(
        () => medications.createMedication(name: 'Occasional'),
      );
      await tester.pumpWidget(
        MainApp(medications: medications, intakes: intakes),
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Gelegentliche Einnahme erfassen'));
      await _tap(tester, find.text('Occasional'));
      expect(find.byType(DropdownButton<int>), findsNothing);
      expect(
        await tester.runAsync(() => medications.watchSchedules(id!).first),
        isEmpty,
      );
      await _tap(tester, find.widgetWithText(FilledButton, 'Genommen'));
      expect(find.text('Bestätigt'), findsOneWidget);
      await _tap(tester, find.text('Rückgängig'));
      expect(find.text('Nicht bestätigt'), findsOneWidget);
      final todayRows = (await tester.runAsync(
        () => medications.watchDailyIntakes(medications.today).first,
      ))!;
      expect(
        await tester.runAsync(
          () => intakes.historyFor(todayRows.single.intake),
        ),
        hasLength(2),
      );
      await _tap(
        tester,
        find.widgetWithText(NavigationDestination, 'Medikamente'),
      );
      await _tap(tester, find.text('Occasional'));
      await _tap(tester, find.text('Gelegentliche Einnahme erfassen'));
      final beforeConfirm = await tester.runAsync(
        () => medications.watchDailyIntakes(medications.today).first,
      );
      expect(beforeConfirm, hasLength(1));
      await _tap(tester, find.widgetWithText(FilledButton, 'Genommen'));
      final afterConfirm = (await tester.runAsync(
        () => medications.watchDailyIntakes(medications.today).first,
      ))!;
      expect(afterConfirm, hasLength(2));
      expect(
        afterConfirm.where(
          (entry) => entry.latestEvent?.isConfirmation == true,
        ),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'calendar supports timeline zoom, month boundaries and future-day navigation',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final clock = DateTime(2026, 12, 31, 12);
      final medications = MedicationRepository(db, now: () => clock);
      await tester.pumpWidget(
        MainApp(
          medications: medications,
          intakes: IntakeRepository(db, now: () => clock),
        ),
      );
      await tester.pumpAndSettle();
      final before = tester
          .widget<MedicationCalendar>(find.byType(MedicationCalendar))
          .hourHeight;
      await _tap(tester, find.byTooltip('Zeitleiste vergrößern'));
      expect(
        tester
            .widget<MedicationCalendar>(find.byType(MedicationCalendar))
            .hourHeight,
        greaterThan(before),
      );
      final calendar = find.byType(MedicationCalendar);
      final heightBeforePinch = tester
          .widget<MedicationCalendar>(calendar)
          .hourHeight;
      final center = tester.getCenter(calendar);
      final left = await tester.startGesture(
        center - const Offset(25, 0),
        pointer: 1,
      );
      final right = await tester.startGesture(
        center + const Offset(25, 0),
        pointer: 2,
      );
      await tester.pump();
      await left.moveTo(center - const Offset(50, 0));
      await right.moveTo(center + const Offset(50, 0));
      await tester.pump();
      await left.up();
      await right.up();
      await tester.pumpAndSettle();
      expect(
        tester.widget<MedicationCalendar>(calendar).hourHeight,
        greaterThan(heightBeforePinch),
      );
      await _tap(tester, find.text('Monat'));
      await _tap(tester, find.byTooltip('Nächster Zeitraum'));
      final january = LocalDate.fromDateTime(DateTime(2027, 1, 1));
      expect(
        tester
            .widget<MedicationCalendar>(find.byType(MedicationCalendar))
            .selected,
        january,
      );
      await _tap(tester, find.widgetWithText(TextButton, 'Heute'));
      expect(
        tester
            .widget<MedicationCalendar>(find.byType(MedicationCalendar))
            .selected,
        medications.today,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}
