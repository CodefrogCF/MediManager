import 'package:flutter/material.dart';

import '../domain/local_date.dart';
import '../domain/medication.dart';
import 'labels.dart';

typedef ScheduleDraft = ({
  Recurrence recurrence,
  int? minutesAfterMidnight,
  LocalDate startsOn,
  LocalDate? endsBefore,
  String? label,
});

class ScheduleEditor extends StatefulWidget {
  const ScheduleEditor({
    required this.today,
    this.schedule,
    this.previousEnd,
    this.initialDate,
    this.initialMinute,
    this.initialOneOff = false,
    this.recordIntake = false,
    this.medicationName,
    super.key,
  });

  final LocalDate today;
  final MedicationSchedule? schedule;
  final LocalDate? previousEnd;
  final LocalDate? initialDate;
  final int? initialMinute;
  final bool initialOneOff;
  final bool recordIntake;
  final String? medicationName;

  @override
  State<ScheduleEditor> createState() => _ScheduleEditorState();
}

class _ScheduleEditorState extends State<ScheduleEditor> {
  late bool _daily;
  late bool _once;
  late final Set<int> _weekdays;
  late LocalDate _start;
  LocalDate? _lastDay;
  TimeOfDay? _time;
  String? _error;
  String? _label;

  bool get _started {
    final schedule = widget.schedule;
    return schedule != null && !widget.today.isBefore(schedule.startsOn);
  }

  @override
  void initState() {
    super.initState();
    final schedule = widget.schedule;
    _once = schedule?.isOneOff ?? widget.initialOneOff;
    _daily = schedule?.recurrence.isDaily ?? true;
    _label = schedule?.label;
    _weekdays = _daily ? {} : schedule!.recurrence.weekdays;
    _start =
        schedule?.changeBoundary(widget.today) ??
        widget.initialDate ??
        widget.today;
    _lastDay = schedule?.endsBefore?.plusDays(-1);
    final minutes = schedule?.minutesAfterMidnight ?? widget.initialMinute;
    if (minutes != null) {
      _time = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
    }
  }

  @override
  Widget build(BuildContext context) {
    final time = _time;
    final lastDay = _lastDay;
    return AlertDialog(
      scrollable: true,
      title: Text(
        widget.recordIntake
            ? context.l10n.recordUnplanned
            : widget.schedule == null
            ? context.l10n.addSchedule
            : context.l10n.editSchedule,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.medicationName case final name?)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(name, style: Theme.of(context).textTheme.titleMedium),
            ),
          if (widget.recordIntake) Text(context.l10n.unplannedDetails),
          if (!widget.recordIntake)
            TextFormField(
              initialValue: _label,
              decoration: InputDecoration(labelText: context.l10n.slotLabel),
              onChanged: (label) => _label = label,
            ),
          if (!widget.recordIntake)
            DropdownButton<int>(
              isExpanded: true,
              value: _once
                  ? 0
                  : _daily
                  ? 1
                  : 2,
              items: [
                DropdownMenuItem(value: 0, child: Text(context.l10n.once)),
                DropdownMenuItem(value: 1, child: Text(context.l10n.daily)),
                DropdownMenuItem(value: 2, child: Text(context.l10n.weekly)),
              ],
              onChanged: (frequency) => setState(() {
                if (_once && frequency != 0) _lastDay = null;
                _once = frequency == 0;
                _daily = frequency != 2;
                _error = null;
              }),
            ),
          if (!_once && !_daily)
            Wrap(
              spacing: 6,
              children: [
                for (var day = DateTime.monday; day <= DateTime.sunday; day++)
                  FilterChip(
                    label: Text(Labels.weekdays(context)[day - 1]),
                    selected: _weekdays.contains(day),
                    onSelected: (selected) => setState(() {
                      selected ? _weekdays.add(day) : _weekdays.remove(day);
                      _error = null;
                    }),
                  ),
              ],
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              widget.recordIntake || _once
                  ? context.l10n.intakeDate
                  : _started
                  ? context.l10n.planChangesFrom
                  : context.l10n.startDate,
            ),
            subtitle: Text(Labels.date(context, _start)),
            onTap: _started ? null : _pickStart,
          ),
          if (!_once && !widget.recordIntake)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.l10n.endDate),
              subtitle: Text(
                lastDay == null
                    ? context.l10n.noEndDate
                    : Labels.date(context, lastDay),
              ),
              onTap: _pickEnd,
              trailing: lastDay == null
                  ? null
                  : IconButton(
                      tooltip: context.l10n.removeEndDate,
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() {
                        _lastDay = null;
                        _error = null;
                      }),
                    ),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              widget.recordIntake
                  ? context.l10n.reportedTime
                  : context.l10n.time,
            ),
            subtitle: Text(
              time == null
                  ? context.l10n.noTime
                  : Labels.timeOfDay(context, time),
            ),
            onTap: _pickTime,
            trailing: time == null
                ? null
                : IconButton(
                    tooltip: context.l10n.removeTime,
                    icon: const Icon(Icons.clear),
                    onPressed: () => setState(() => _time = null),
                  ),
          ),
          if (_error case final error?)
            Text(
              error,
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
          onPressed: _submit,
          child: Text(
            widget.recordIntake ? context.l10n.taken : context.l10n.save,
          ),
        ),
      ],
    );
  }

  Future<LocalDate?> _pickDate(LocalDate first, LocalDate initial) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(first)
          ? first.calendarDate
          : initial.calendarDate,
      firstDate: first.calendarDate,
      lastDate: widget.recordIntake
          ? widget.today.calendarDate
          : DateTime(widget.today.calendarDate.year + 100, 12, 31),
      currentDate: widget.today.calendarDate,
    );
    return picked == null ? null : LocalDate.fromDateTime(picked);
  }

  Future<void> _pickStart() async {
    final previousEnd = widget.previousEnd;
    final earliest = widget.recordIntake
        ? LocalDate.fromDateTime(DateTime(1))
        : previousEnd != null && widget.today.isBefore(previousEnd)
        ? previousEnd
        : widget.today;
    final selected = await _pickDate(earliest, _start);
    if (!mounted || selected == null) return;
    setState(() {
      _start = selected;
      _error = null;
    });
  }

  Future<void> _pickEnd() async {
    final selected = await _pickDate(_start, _lastDay ?? _start);
    if (!mounted || selected == null) return;
    setState(() {
      _lastDay = selected;
      _error = null;
    });
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 8, minute: 0),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (mounted && time != null) setState(() => _time = time);
  }

  void _submit() {
    final lastDay = _lastDay;
    final time = _time;
    if (!_once && !_daily && _weekdays.isEmpty) {
      setState(() => _error = context.l10n.selectWeekday);
      return;
    }
    if (!_once && lastDay != null && lastDay.isBefore(_start)) {
      setState(() => _error = context.l10n.invalidEndDate);
      return;
    }
    Navigator.pop<ScheduleDraft>(context, (
      recurrence: _once || _daily
          ? const Recurrence.daily()
          : Recurrence.weekly(_weekdays),
      minutesAfterMidnight: time == null ? null : time.hour * 60 + time.minute,
      startsOn: _start,
      endsBefore: _once ? _start.plusDays(1) : lastDay?.plusDays(1),
      label: _label,
    ));
  }
}
