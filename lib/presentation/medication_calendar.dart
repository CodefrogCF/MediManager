import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/medication_repository.dart';
import '../domain/local_date.dart';
import 'labels.dart';

enum MedicationCalendarView { week, month }

/// Calendar navigation never records an intake. Actions use the day's cards.
class MedicationCalendar extends StatefulWidget {
  const MedicationCalendar({
    required this.first,
    required this.selected,
    required this.today,
    required this.entries,
    required this.view,
    required this.onSelectDate,
    required this.onCreate,
    required this.onOpenIntake,
    required this.hourHeight,
    required this.onZoom,
    super.key,
  });

  final LocalDate first;
  final LocalDate selected;
  final LocalDate today;
  final List<DailyIntake> entries;
  final MedicationCalendarView view;
  final ValueChanged<LocalDate> onSelectDate;
  final void Function(LocalDate date, int minute) onCreate;
  final ValueChanged<DailyIntake> onOpenIntake;
  final double hourHeight;
  final ValueChanged<double> onZoom;

  @override
  State<MedicationCalendar> createState() => _MedicationCalendarState();
}

class _MedicationCalendarState extends State<MedicationCalendar> {
  final _vertical = ScrollController();
  final _horizontal = ScrollController();
  final _monthHorizontal = ScrollController();
  double _pinchHeight = 72;
  final _pointers = <int, Offset>{};
  double? _pinchDistance;
  bool _positioned = false;
  List<double> _hourOffsets = [];
  double? _zoomAnchor;
  double? _viewportWidth;
  double? _textScale;

  void _releasePointer(int pointer) {
    _pointers.remove(pointer);
    if (_pinchDistance != null && _pointers.length < 2) {
      setState(() => _pinchDistance = null);
    }
  }

  @override
  void didUpdateWidget(MedicationCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.first != widget.first || oldWidget.view != widget.view) {
      _positioned = false;
    } else if (oldWidget.hourHeight != widget.hourHeight &&
        _vertical.hasClients &&
        _hourOffsets.isNotEmpty) {
      final center =
          _vertical.offset + _vertical.position.viewportDimension / 2;
      final hour = (_hourOffsets.indexWhere((offset) => offset > center) - 1)
          .clamp(0, 23);
      _zoomAnchor =
          hour +
          (center - _hourOffsets[hour]) /
              (_hourOffsets[hour + 1] - _hourOffsets[hour]);
    }
  }

  @override
  void dispose() {
    _vertical.dispose();
    _horizontal.dispose();
    _monthHorizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.view == MedicationCalendarView.month
      ? _month(context)
      : _week(context);

  Widget _week(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final cellWidth = math.max(124.0, 100 * scale);
    final groups = <(int, int), List<DailyIntake>>{};
    for (final entry in widget.entries) {
      final day = entry.intake.scheduledDate.epochDay - widget.first.epochDay;
      final hour = entry.schedule.minutesAfterMidnight;
      groups
          .putIfAbsent((day, hour == null ? -1 : hour ~/ 60), () => [])
          .add(entry);
    }
    final heights = List.generate(24, (hour) {
      final count = List.generate(
        7,
        (day) => groups[(day, hour)]?.length ?? 0,
      ).reduce(math.max);
      return math.max(widget.hourHeight, count * (48 * scale + 8) + 8);
    });
    final offsets = <double>[0];
    for (final height in heights) {
      offsets.add(offsets.last + height);
    }
    _hourOffsets = offsets;
    final zoom = _zoomAnchor;
    if (zoom != null) {
      _zoomAnchor = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_vertical.hasClients) return;
        final hour = zoom.floor().clamp(0, 23);
        final center = offsets[hour] + (zoom - hour) * heights[hour];
        _vertical.jumpTo(
          (center - _vertical.position.viewportDimension / 2).clamp(
            0,
            _vertical.position.maxScrollExtent,
          ),
        );
      });
    }
    final untimedCount = List.generate(
      7,
      (day) => groups[(day, -1)]?.length ?? 0,
    ).reduce(math.max);
    final untimedHeight = untimedCount == 0 ? 0.0 : math.max(56.0, 48 * scale);
    final headerHeight = math.max(64.0, 48 * scale);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(constraints.maxWidth - 52, cellWidth * 7);
        final dayWidth = width / 7;
        if (!_positioned ||
            _viewportWidth != constraints.maxWidth ||
            _textScale != scale) {
          _viewportWidth = constraints.maxWidth;
          _textScale = scale;
          _positioned = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (_vertical.hasClients) {
              final timed = widget.entries
                  .where((e) => e.intake.scheduledDate == widget.selected)
                  .map((e) => e.schedule.minutesAfterMidnight)
                  .whereType<int>();
              final firstHour = timed.isEmpty
                  ? 7
                  : (timed.first ~/ 60 - 1).clamp(0, 23);
              _vertical.jumpTo(
                offsets[firstHour].clamp(0, _vertical.position.maxScrollExtent),
              );
            }
            if (_horizontal.hasClients) {
              final index = widget.selected.epochDay - widget.first.epochDay;
              _horizontal.jumpTo(
                (index * dayWidth - dayWidth).clamp(
                  0,
                  _horizontal.position.maxScrollExtent,
                ),
              );
            }
          });
        }
        return Listener(
          onPointerDown: (event) {
            _pointers[event.pointer] = event.localPosition;
            if (_pointers.length == 2) {
              _pinchHeight = widget.hourHeight;
              final points = _pointers.values.toList();
              setState(
                () => _pinchDistance = (points.first - points.last).distance,
              );
            }
          },
          onPointerMove: (event) {
            _pointers[event.pointer] = event.localPosition;
            final distance = _pinchDistance;
            if (distance != null && distance > 0 && _pointers.length == 2) {
              final points = _pointers.values.toList();
              widget.onZoom(
                _pinchHeight * (points.first - points.last).distance / distance,
              );
            }
          },
          onPointerUp: (event) => _releasePointer(event.pointer),
          onPointerCancel: (event) => _releasePointer(event.pointer),
          child: Row(
            children: [
              SizedBox(
                width: 52,
                child: Column(
                  children: [
                    SizedBox(height: headerHeight),
                    if (untimedHeight > 0)
                      SizedBox(
                        height: untimedHeight,
                        child: Tooltip(
                          message: context.l10n.noTime,
                          child: const Icon(Icons.schedule_outlined),
                        ),
                      ),
                    Expanded(
                      child: ClipRect(
                        child: ListenableBuilder(
                          listenable: _vertical,
                          builder: (context, _) => Stack(
                            children: [
                              for (var hour = 0; hour < 24; hour++)
                                Positioned(
                                  left: 2,
                                  right: 4,
                                  top:
                                      offsets[hour] +
                                      4 -
                                      (_vertical.hasClients
                                          ? _vertical.offset
                                          : 0),
                                  child: Text(
                                    Labels.scheduleTime(context, hour * 60),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall,
                                    textAlign: TextAlign.end,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Scrollbar(
                  controller: _horizontal,
                  thumbVisibility: true,
                  notificationPredicate: (notification) =>
                      notification.depth == 0,
                  child: SingleChildScrollView(
                    controller: _horizontal,
                    physics: _pinchDistance == null
                        ? null
                        : const NeverScrollableScrollPhysics(),
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: width,
                      child: Column(
                        children: [
                          SizedBox(
                            height: headerHeight,
                            child: Row(
                              children: [
                                for (var day = 0; day < 7; day++)
                                  SizedBox(
                                    width: dayWidth,
                                    child: _dayHeader(
                                      context,
                                      widget.first.plusDays(day),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (untimedHeight > 0)
                            SizedBox(
                              height: untimedHeight,
                              child: Row(
                                children: [
                                  for (var day = 0; day < 7; day++)
                                    SizedBox(
                                      width: dayWidth,
                                      child: TextButton(
                                        onPressed: () => widget.onSelectDate(
                                          widget.first.plusDays(day),
                                        ),
                                        child: Text(
                                          '${context.l10n.noTime}\n${groups[(day, -1)]?.length ?? 0}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          Expanded(
                            child: Scrollbar(
                              controller: _vertical,
                              child: SingleChildScrollView(
                                controller: _vertical,
                                physics: _pinchDistance == null
                                    ? null
                                    : const NeverScrollableScrollPhysics(),
                                child: Column(
                                  children: [
                                    for (var hour = 0; hour < 24; hour++)
                                      SizedBox(
                                        height: heights[hour],
                                        child: Row(
                                          children: [
                                            for (var day = 0; day < 7; day++)
                                              SizedBox(
                                                width: dayWidth,
                                                child: _cell(
                                                  context,
                                                  widget.first.plusDays(day),
                                                  hour,
                                                  groups[(day, hour)] ?? [],
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _dayHeader(BuildContext context, LocalDate day) {
    final colors = Theme.of(context).colorScheme;
    return TextButton(
      key: ValueKey(('calendar-day', day)),
      style: TextButton.styleFrom(
        backgroundColor: day == widget.selected
            ? colors.primaryContainer
            : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: () => widget.onSelectDate(day),
      child: Text(
        '${Labels.weekdays(context)[day.weekday - 1]} ${day.calendarDate.day}',
        semanticsLabel: Labels.date(context, day),
      ),
    );
  }

  Widget _cell(
    BuildContext context,
    LocalDate date,
    int hour,
    List<DailyIntake> entries,
  ) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: date == widget.today
          ? colors.primary.withValues(alpha: .035)
          : colors.surface,
      child: InkWell(
        key: ValueKey(('calendar-slot', date, hour)),
        onTap: () {
          if (date.isBefore(widget.today) || hour < 0) {
            widget.onSelectDate(date);
          } else {
            widget.onCreate(date, hour * 60);
          }
        },
        child: Semantics(
          label: context.l10n.calendarSlot(
            Labels.date(context, date),
            Labels.scheduleTime(context, hour < 0 ? null : hour * 60),
          ),
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: colors.outlineVariant),
                right: BorderSide(color: colors.outlineVariant),
              ),
            ),
            padding: const EdgeInsets.all(3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final entry in entries) _entry(context, entry)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _entry(BuildContext context, DailyIntake entry) {
    final confirmed = entry.latestEvent?.isConfirmation == true;
    final colors = Theme.of(context).colorScheme;
    final time = Labels.scheduleTime(
      context,
      entry.schedule.minutesAfterMidnight,
    );
    final status = confirmed
        ? context.l10n.confirmedStatus
        : context.l10n.unconfirmedStatus;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: confirmed
            ? colors.surfaceContainerHighest
            : colors.secondaryContainer,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => widget.onOpenIntake(entry),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Semantics(
              label: '${entry.details.name}, $time, $status',
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    confirmed
                        ? Icons.check_circle_outline
                        : Icons.radio_button_unchecked,
                    size: 16,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${entry.details.name}\n$time',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _month(BuildContext context) {
    final groups = <LocalDate, List<DailyIntake>>{};
    for (final entry in widget.entries) {
      groups.putIfAbsent(entry.intake.scheduledDate, () => []).add(entry);
    }
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(constraints.maxWidth, 7 * 48 * scale);
        final headerHeight = math.max(32.0, 28 * scale);
        final colors = Theme.of(context).colorScheme;
        if (!_positioned ||
            _viewportWidth != constraints.maxWidth ||
            _textScale != scale) {
          _viewportWidth = constraints.maxWidth;
          _textScale = scale;
          _positioned = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_monthHorizontal.hasClients) return;
            _monthHorizontal.jumpTo(
              ((widget.selected.weekday - 2) * width / 7).clamp(
                0,
                _monthHorizontal.position.maxScrollExtent,
              ),
            );
          });
        }
        return Scrollbar(
          controller: _monthHorizontal,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _monthHorizontal,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              child: Column(
                children: [
                  SizedBox(
                    height: headerHeight,
                    child: Row(
                      children: [
                        for (final day in Labels.weekdays(context))
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                day,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: GridView.builder(
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        mainAxisExtent:
                            (constraints.maxHeight - headerHeight) / 6,
                      ),
                      itemCount: 42,
                      itemBuilder: (context, index) {
                        final day = widget.first.plusDays(index);
                        final entries = groups[day] ?? [];
                        final confirmed = entries
                            .where(
                              (entry) =>
                                  entry.latestEvent?.isConfirmation == true,
                            )
                            .length;
                        return Semantics(
                          label:
                              '${Labels.date(context, day)}, ${context.l10n.calendarCount(confirmed, entries.length)}',
                          selected: day == widget.selected,
                          child: Material(
                            color: day == widget.selected
                                ? colors.primaryContainer
                                : colors.surface,
                            child: InkWell(
                              key: ValueKey(('calendar-month-day', day)),
                              onTap: () => widget.onSelectDate(day),
                              child: Container(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: colors.outlineVariant,
                                    width: .5,
                                  ),
                                ),
                                padding: const EdgeInsets.all(4),
                                child: Column(
                                  children: [
                                    Text(
                                      '${day.calendarDate.day}',
                                      style: TextStyle(
                                        color:
                                            day.calendarDate.month ==
                                                widget
                                                    .selected
                                                    .calendarDate
                                                    .month
                                            ? colors.onSurface
                                            : colors.onSurfaceVariant
                                                  .withValues(alpha: .65),
                                        fontWeight: day == widget.today
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    ),
                                    if (entries.isNotEmpty)
                                      Flexible(
                                        child: Text(
                                          '$confirmed/${entries.length}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
