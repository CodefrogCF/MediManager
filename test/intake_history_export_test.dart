import 'dart:convert';

import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medimanager/data/app_database.dart';
import 'package:medimanager/data/intake_history_repository.dart';
import 'package:medimanager/data/intake_repository.dart';
import 'package:medimanager/data/medication_repository.dart';
import 'package:medimanager/domain/local_date.dart';
import 'package:medimanager/domain/medication.dart';
import 'package:medimanager/l10n/generated/app_localizations_de.dart';
import 'package:medimanager/l10n/generated/app_localizations_en.dart';
import 'package:medimanager/main.dart';
import 'package:medimanager/presentation/intake_history_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final first = LocalDate.fromDateTime(DateTime(2026, 1, 1));

  test('inclusive history contains pending slots, all actions and historical labels over 42 days', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var now = DateTime(2026, 1, 1, 8, 4);
    final medications = MedicationRepository(db, now: () => now);
    final intakes = IntakeRepository(db, now: () => now);
    final history = IntakeHistoryRepository(db);
    final id = await medications.createMedication(
      name: 'Vitamin D',
      dosage: '1 Tablette',
    );
    final morning = await medications.saveSchedule(
      medicationId: id,
      recurrence: const Recurrence.daily(),
      minutesAfterMidnight: 480,
      startsOn: first,
      endsBefore: null,
    );
    await medications.saveSchedule(
      medicationId: id,
      recurrence: const Recurrence.daily(),
      minutesAfterMidnight: null,
      startsOn: first,
      endsBefore: null,
    );
    final intake = (scheduleId: morning, scheduledDate: first);
    await intakes.confirm(intake);
    now = DateTime(2026, 1, 1, 8, 6);
    await intakes.correct(intake);
    now = DateTime(2026, 1, 1, 8, 7);
    await intakes.confirm(intake, reportedIntakeAt: DateTime(2026, 1, 1, 8));
    now = DateTime(2026, 3, 5);
    await medications.updateMedication(
      id,
      name: 'New name',
      dosage: '2 Tabletten',
    );
    await medications.setActive(id, false);
    final period = await history.period(medications.today);
    expect(period.first, first);
    expect(period.last, medications.today);
    final rows = await history.read(first: first, last: first.plusDays(60));
    expect(rows, hasLength(124)); // 61 days, two slots, two additional actions.
    expect(rows.first.event?.isConfirmation, isTrue);
    expect(rows.first.reversed, isTrue);
    expect(rows[1].event?.isConfirmation, isFalse);
    expect(rows[1].unconfirmedTimed, isTrue);
    expect(rows[2].reportedAt, DateTime(2026, 1, 1, 8));
    expect(rows[2].reversed, isFalse);
    expect(
      rows.every((row) => row.occurrence.details.name == 'Vitamin D'),
      isTrue,
    );
    final day = await history.read(
      first: first.plusDays(60),
      last: first.plusDays(60),
    );
    expect(day, hasLength(2));
    expect(day.where((row) => row.unconfirmedTimed), hasLength(1));
    expect(day.every((row) => row.event == null), isTrue);
    await expectLater(
      history.read(first: first.plusDays(1), last: first),
      throwsArgumentError,
    );
  });

  test('PDF paginates complete long text and more than twenty pages without truncation', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final medications = MedicationRepository(
      db,
      now: () => DateTime(2026, 1, 1),
    );
    final dosage = List.filled(
      100,
      'Äußere Dosierungsbeschreibung mit µg.\n',
    ).join();
    final id = await medications.createMedication(
      name: 'Präparat ÄÖÜ',
      dosage: dosage,
    );
    await medications.saveSchedule(
      medicationId: id,
      recurrence: const Recurrence.daily(),
      minutesAfterMidnight: 480,
      startsOn: first,
      endsBefore: null,
    );
    final rows = await IntakeHistoryRepository(db)
        .read(first: first, last: first.plusDays(20));
    final bytes = await IntakeHistoryPdf.build(
      rows: rows,
      first: first,
      last: first.plusDays(20),
      l10n: AppLocalizationsDe(),
      fontData: await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
      generatedAt: DateTime(2026, 2, 1, 12),
    );
    final source = latin1.decode(bytes);
    expect(source.startsWith('%PDF-'), isTrue);
    expect(
      RegExp(r'/Type\s*/Page\b').allMatches(source).length,
      greaterThan(20),
    );
  });

  test('empty history exports a valid localized PDF', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    expect(await IntakeHistoryRepository(db).period(first), (
      first: first,
      last: first,
    ));
    final rows = await IntakeHistoryRepository(db)
        .read(first: first, last: first);
    expect(rows, isEmpty);
    final bytes = await IntakeHistoryPdf.build(
      rows: rows,
      first: first,
      last: first,
      l10n: AppLocalizationsEn(),
      fontData: await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
      generatedAt: DateTime(2026, 1, 1, 12),
    );
    expect(latin1.decode(bytes).startsWith('%PDF-'), isTrue);
  });

  testWidgets(
    'archive PDF export selects a period, writes a PDF and never confirms pending intakes',
    (tester) async {
      final picker = _HistoryFilePicker();
      final previous = FilePickerPlatform.instance;
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = previous);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime(2026, 1, 3, 12);
      final medications = MedicationRepository(db, now: () => now);
      final intakes = IntakeRepository(db, now: () => now);
      await tester.runAsync(() async {
        final earlier = MedicationRepository(
          db,
          now: () => DateTime(2026, 1, 1),
        );
        final id = await earlier.createMedication(name: 'Vitamin D');
        await earlier.saveSchedule(
          medicationId: id,
          recurrence: const Recurrence.daily(),
          minutesAfterMidnight: 480,
          startsOn: first,
          endsBefore: null,
        );
      });
      await tester.pumpWidget(
        MainApp(
          medications: medications,
          intakes: intakes,
          history: IntakeHistoryRepository(db),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, 'Verlauf'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Verlauf als PDF exportieren'));
      await tester.pumpAndSettle();
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      final range = tester
          .widget<DateRangePickerDialog>(find.byType(DateRangePickerDialog))
          .initialDateRange!;
      expect(LocalDate.fromDateTime(range.start), first);
      expect(LocalDate.fromDateTime(range.end), medications.today);
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(DateRangePickerDialog),
        matching: find.byType(TextField),
      );
      final material = MaterialLocalizations.of(
        tester.element(find.byType(DateRangePickerDialog)),
      );
      await tester.enterText(
        fields.first,
        material.formatCompactDate(DateTime(2026, 1, 2)),
      );
      await tester.enterText(
        fields.last,
        material.formatCompactDate(DateTime(2026, 1, 3)),
      );
      await tester.runAsync(() async {
        await tester.tap(find.text(material.okButtonLabel));
        await tester.pumpAndSettle();
      });
      await tester.pumpAndSettle();
      expect(picker.mimeType, 'application/pdf');
      expect(picker.fileName, 'medimanager-2026-01-02-2026-01-03.pdf');
      expect(latin1.decode(picker.bytes!).startsWith('%PDF-'), isTrue);
      expect(
        await tester.runAsync(() => db.select(db.intakeEvents).get()),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}

class _HistoryFilePicker extends FilePickerPlatform {
  Uint8List? bytes;
  String? fileName;
  String? mimeType;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    this.fileName = fileName;
    this.bytes = bytes;
    this.mimeType = mimeType;
    return Uri.parse('file:///history.pdf');
  }
}
