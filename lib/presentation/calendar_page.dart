import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/android_reminders.dart';
import '../data/intake_repository.dart';
import '../data/medication_repository.dart';
import '../domain/local_date.dart';
import 'intake_card.dart';
import 'labels.dart';
import 'medication_calendar.dart';
import 'plan_flow.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage({
    required this.today,
    required this.medications,
    required this.intakes,
    this.reminders,
    this.onSettings,
    super.key,
  });

  final LocalDate today;
  final MedicationRepository medications;
  final IntakeRepository intakes;
  final AndroidReminders? reminders;
  final VoidCallback? onSettings;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late LocalDate _selected = widget.today;
  MedicationCalendarView _view = MedicationCalendarView.week;
  double _hourHeight = 72;
  late Stream<List<DailyIntake>> _entries;
  final _agenda = GlobalKey();
  bool _creating = false;

  LocalDate get _first {
    final date = _selected.calendarDate;
    final anchor = _view == MedicationCalendarView.month
        ? LocalDate.fromDateTime(DateTime.utc(date.year, date.month))
        : _selected;
    return anchor.plusDays(1 - anchor.weekday);
  }

  void _load() {
    _entries = widget.medications.watchIntakes(
      _first,
      _first.plusDays(_view == MedicationCalendarView.week ? 7 : 42),
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CalendarPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.today != widget.today && _selected == oldWidget.today) {
      _select(widget.today);
    }
  }

  void _select(LocalDate day) {
    final previousFirst = _first;
    setState(() {
      _selected = day;
      if (_first != previousFirst) _load();
    });
  }

  void _move(int direction) {
    if (_view == MedicationCalendarView.week) {
      _select(_selected.plusDays(7 * direction));
    } else {
      final date = _selected.calendarDate;
      _select(
        LocalDate.fromDateTime(DateTime.utc(date.year, date.month + direction)),
      );
    }
  }

  Future<void> _create({
    LocalDate? date,
    int? minute,
    bool record = false,
  }) async {
    if (_creating) return;
    _creating = true;
    final selected = date ?? _selected;
    final initial = record
        ? (widget.today.isBefore(selected) ? widget.today : selected)
        : (selected.isBefore(widget.today) ? widget.today : selected);
    try {
      final saved = await editMedicationSchedule(
        context,
        widget.medications,
        initialDate: initial,
        initialMinute: minute,
        oneOff: true,
        recordIntake: record ? widget.intakes : null,
      );
      if (saved != null && mounted) {
        // The user can change the date in the editor. Follow the saved intake.
        _select(saved.scheduledDate);
      }
    } finally {
      _creating = false;
    }
  }

  void _openIntake(DailyIntake entry) {
    _select(entry.intake.scheduledDate);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final agenda = _agenda.currentContext;
      if (agenda != null) {
        Scrollable.ensureVisible(
          agenda,
          duration: const Duration(milliseconds: 200),
          alignment: 0,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final first = _first;
    final month = _view == MedicationCalendarView.month;
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final colors = Theme.of(context).colorScheme;
    final title = month
        ? DateFormat.yMMMM(Localizations.localeOf(context).toLanguageTag())
              .format(_selected.calendarDate)
        : '${Labels.date(context, first)} – ${Labels.date(context, first.plusDays(6))}';
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.calendar),
        actions: [
          if (widget.onSettings != null)
            IconButton(
              tooltip: context.l10n.settings,
              onPressed: widget.onSettings,
              icon: const Icon(Icons.settings_outlined),
            ),
        ],
      ),
      body: StreamBuilder(
        stream: _entries,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text(context.l10n.loadError));
          }
          final entries = snapshot.data;
          if (entries == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final selected = entries
              .where((e) => e.intake.scheduledDate == _selected)
              .toList();
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          SegmentedButton<MedicationCalendarView>(
                            showSelectedIcon: false,
                            segments: [
                              ButtonSegment(
                                value: MedicationCalendarView.week,
                                label: Text(context.l10n.week),
                              ),
                              ButtonSegment(
                                value: MedicationCalendarView.month,
                                label: Text(context.l10n.month),
                              ),
                            ],
                            selected: {_view},
                            onSelectionChanged: (selection) => setState(() {
                              _view = selection.single;
                              _load();
                            }),
                          ),
                          if (!month)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: context.l10n.zoomOut,
                                  onPressed: _hourHeight > 48
                                      ? () => setState(
                                          () => _hourHeight = (_hourHeight - 24)
                                              .clamp(48, 192),
                                        )
                                      : null,
                                  icon: const Icon(Icons.zoom_out),
                                ),
                                IconButton(
                                  tooltip: context.l10n.zoomIn,
                                  onPressed: _hourHeight < 192
                                      ? () => setState(
                                          () => _hourHeight = (_hourHeight + 24)
                                              .clamp(48, 192),
                                        )
                                      : null,
                                  icon: const Icon(Icons.zoom_in),
                                ),
                              ],
                            ),
                          TextButton(
                            onPressed: () => _select(widget.today),
                            child: Text(context.l10n.today),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          IconButton(
                            tooltip: context.l10n.previousPeriod,
                            onPressed: () => _move(-1),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Expanded(
                            child: Text(
                              title,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          IconButton(
                            tooltip: context.l10n.nextPeriod,
                            onPressed: () => _move(1),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Container(
                  height: month
                      ? 6 * math.max(48, 40 * textScale) +
                            math.max(32, 28 * textScale)
                      : (MediaQuery.sizeOf(context).height * .36).clamp(
                          220.0,
                          320.0,
                        ),
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.outlineVariant),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: MedicationCalendar(
                    first: first,
                    selected: _selected,
                    today: widget.today,
                    entries: entries,
                    view: _view,
                    onSelectDate: _select,
                    onOpenIntake: _openIntake,
                    onCreate: (date, minute) =>
                        _create(date: date, minute: minute),
                    hourHeight: _hourHeight,
                    onZoom: (height) =>
                        setState(() => _hourHeight = height.clamp(48, 192)),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  key: _agenda,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              Labels.date(context, _selected),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            tooltip: context.l10n.addSchedule,
                            onPressed: () => _create(),
                            icon: const Icon(Icons.add),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => _create(record: true),
                          icon: const Icon(Icons.edit_note_outlined),
                          label: Text(context.l10n.recordUnplanned),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (selected.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _selected == widget.today
                          ? context.l10n.emptyToday
                          : context.l10n.emptyDate,
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final entry in selected)
                        IntakeCard(
                          key: ValueKey(entry.intake),
                          entry: entry,
                          intakes: widget.intakes,
                          reminders: widget.reminders,
                          retrospective: _selected.isBefore(widget.today),
                          allowConfirmation: !widget.today.isBefore(_selected),
                        ),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          );
        },
      ),
    );
  }
}
