import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/intake_history_repository.dart';
import '../domain/local_date.dart';
import 'intake_history_pdf.dart';
import 'labels.dart';

class IntakeHistoryExport extends StatefulWidget {
  const IntakeHistoryExport({
    required this.repository,
    required this.today,
    super.key,
  });

  final IntakeHistoryRepository repository;
  final LocalDate today;

  @override
  State<IntakeHistoryExport> createState() => _IntakeHistoryExportState();
}

class _IntakeHistoryExportState extends State<IntakeHistoryExport> {
  bool _busy = false;

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final period = await widget.repository.period(widget.today);
      if (!mounted) return;
      final selected = await showDateRangePicker(
        context: context,
        firstDate: period.first.calendarDate,
        lastDate: period.last.calendarDate,
        currentDate: widget.today.calendarDate,
        initialDateRange: DateTimeRange(
          start: period.first.calendarDate,
          end: period.last.calendarDate,
        ),
        helpText: context.l10n.pdfSelectPeriod,
        saveText: context.l10n.exportHistoryPdf,
      );
      if (selected == null || !mounted) return;
      final first = LocalDate.fromDateTime(selected.start);
      final last = LocalDate.fromDateTime(selected.end);
      final rows = await widget.repository.read(first: first, last: last);
      final font = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      if (!mounted) return;
      final data = await IntakeHistoryPdf.build(
        rows: rows,
        first: first,
        last: last,
        l10n: context.l10n,
        fontData: font,
        generatedAt: DateTime.now(),
      );
      if (!mounted) return;
      String fileDate(LocalDate date) =>
          date.calendarDate.toIso8601String().split('T').first;
      final written = await FilePicker.saveFile(
        fileName: 'medimanager-${fileDate(first)}-${fileDate(last)}.pdf',
        bytes: data,
        dialogTitle: context.l10n.exportHistoryPdf,
        mimeType: 'application/pdf',
      );
      if (!mounted) return;
      if (kIsWeb || written != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              kIsWeb
                  ? context.l10n.backupDownloadStarted
                  : context.l10n.pdfSaved,
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l10n.pdfExportError)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.l10n.exportHistoryPdf,
    onPressed: _busy ? null : _export,
    icon: Icon(
      _busy ? Icons.hourglass_empty_outlined : Icons.picture_as_pdf_outlined,
    ),
  );
}
