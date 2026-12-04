import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/intake_history_repository.dart';
import '../domain/local_date.dart';
import '../l10n/generated/app_localizations.dart';

abstract final class IntakeHistoryPdf {
  static Future<Uint8List> build({
    required List<IntakeHistoryRow> rows,
    required LocalDate first,
    required LocalDate last,
    required AppLocalizations l10n,
    required ByteData fontData,
    required DateTime generatedAt,
  }) async {
    await initializeDateFormatting(l10n.localeName);
    final font = pw.Font.ttf(fontData);
    final document = pw.Document(title: l10n.history, author: l10n.app);
    final dates = DateFormat.yMd(l10n.localeName);
    final times = DateFormat.Hm(l10n.localeName);
    String date(LocalDate value) => dates.format(value.calendarDate);
    String timestamp(DateTime value) =>
        '${dates.format(value.toLocal())} ${times.format(value.toLocal())}';
    String intakeTime(IntakeHistoryRow row) {
      final reported = row.reportedAt;
      final confirmed = row.confirmedAt;
      final minute = row.occurrence.schedule.minutesAfterMidnight;
      if (reported != null) {
        return '${date(row.occurrence.intake.scheduledDate)}\n${l10n.pdfReportedTime(timestamp(reported))}';
      }
      if (confirmed != null) {
        return '${date(row.occurrence.intake.scheduledDate)}\n${l10n.pdfConfirmedTime(times.format(confirmed))}';
      }
      final time = minute == null
          ? l10n.noTime
          : l10n.pdfPlannedTime(
              '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}',
            );
      return '${date(row.occurrence.intake.scheduledDate)}\n$time';
    }

    String status(IntakeHistoryRow row) {
      final event = row.event;
      if (event == null) return l10n.unconfirmedStatus;
      if (!event.isConfirmation) {
        return '${l10n.correctedStatus}\n${l10n.unconfirmedStatus}';
      }
      return row.reversed ? l10n.pdfReversedConfirmation : l10n.confirmedStatus;
    }

    final tableRows = <({List<String> cells, bool red})>[];
    for (final row in rows) {
      final cells = [
        intakeTime(row),
        row.occurrence.details.name,
        row.occurrence.details.dosage ?? '-',
        status(row),
        row.event == null ? '-' : timestamp(row.event!.recordedAt),
      ].map(_pieces).toList();
      final count = cells
          .map((parts) => parts.length)
          .reduce((a, b) => a > b ? a : b);
      for (var part = 0; part < count; part++) {
        tableRows.add((
          cells: [
            for (var column = 0; column < cells.length; column++)
              part < cells[column].length
                  ? cells[column][part]
                  : column == 0
                  ? l10n.pdfContinuation
                  : '',
          ],
          red: row.unconfirmedTimed,
        ));
      }
    }
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(32),
        maxPages: tableRows.length + 2,
        theme: pw.ThemeData.withFont(
          base: font,
          bold: font,
          italic: font,
          boldItalic: font,
        ),
        header: (_) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 12),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                '${l10n.app} - ${l10n.history}',
                style: const pw.TextStyle(fontSize: 18, color: PdfColors.black),
              ),
              pw.SizedBox(height: 5),
              pw.Text(
                l10n.periodRange(date(first), date(last)),
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.black),
              ),
            ],
          ),
        ),
        footer: (context) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 10),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                l10n.pdfGeneratedAt(timestamp(generatedAt)),
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.black),
              ),
              pw.Text(
                l10n.pdfPage(context.pageNumber, context.pagesCount),
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.black),
              ),
            ],
          ),
        ),
        build: (_) => [
          pw.Text(
            l10n.pdfHistoryExplanation,
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.black),
          ),
          pw.SizedBox(height: 12),
          if (rows.isEmpty) pw.Text(l10n.noHistory),
          if (rows.isNotEmpty)
            pw.TableHelper.fromTextArray(
              headers: [
                l10n.pdfIntakeDateTime,
                l10n.pdfMedication,
                l10n.pdfDosage,
                l10n.pdfStatus,
                l10n.pdfRecordedAt,
              ],
              data: [for (final row in tableRows) row.cells],
              columnWidths: {
                0: const pw.FlexColumnWidth(2.1),
                1: const pw.FlexColumnWidth(2.1),
                2: const pw.FlexColumnWidth(1.8),
                3: const pw.FlexColumnWidth(1.8),
                4: const pw.FlexColumnWidth(1.5),
              },
              headerAlignment: pw.Alignment.topLeft,
              headerStyle: const pw.TextStyle(
                fontSize: 9,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColor.fromInt(0xff335e3c),
              ),
              cellStyle: const pw.TextStyle(
                fontSize: 9,
                color: PdfColors.black,
              ),
              textStyleBuilder: (column, data, row) =>
                  row > 0 && tableRows[row - 1].red
                  ? const pw.TextStyle(
                      fontSize: 9,
                      color: PdfColor.fromInt(0xffb3261e),
                    )
                  : null,
              cellPadding: const pw.EdgeInsets.all(7),
              border: const pw.TableBorder(
                horizontalInside: pw.BorderSide(
                  color: PdfColors.grey300,
                  width: .5,
                ),
              ),
              oddRowDecoration: const pw.BoxDecoration(
                color: PdfColors.grey100,
              ),
            ),
        ],
      ),
    );
    return document.save();
  }

  /// Keep long free-text fields intact while allowing the table to paginate.
  static List<String> _pieces(String text) {
    final result = <String>[];
    var part = StringBuffer();
    var lines = 0;
    for (final rune in text.runes) {
      part.writeCharCode(rune);
      if (rune == 10) lines++;
      if (part.length >= 400 || lines >= 12) {
        result.add(part.toString());
        part = StringBuffer();
        lines = 0;
      }
    }
    if (part.isNotEmpty || result.isEmpty) result.add(part.toString());
    return result;
  }
}
