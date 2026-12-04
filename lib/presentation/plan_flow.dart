import 'package:flutter/material.dart';

import '../data/intake_repository.dart';
import '../data/medication_repository.dart';
import '../domain/local_date.dart';
import '../domain/intake_event.dart';
import '../domain/medication.dart';
import 'labels.dart';
import 'medication_editor.dart';
import 'schedule_editor.dart';

Future<ScheduledIntake?> editMedicationSchedule(
  BuildContext context,
  MedicationRepository medications, {
  int? medicationId,
  MedicationSchedule? schedule,
  LocalDate? previousEnd,
  LocalDate? initialDate,
  int? initialMinute,
  bool oneOff = false,
  IntakeRepository? recordIntake,
}) async {
  final id =
      medicationId ??
      await showModalBottomSheet<int>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (_) => _MedicationPicker(medications: medications),
      );
  if (id == null || !context.mounted) return null;
  try {
    final medication = await medications.getMedication(id);
    if (!context.mounted) return null;
    final draft = await showDialog<ScheduleDraft>(
      context: context,
      builder: (_) => ScheduleEditor(
        today: medications.today,
        schedule: schedule,
        previousEnd: previousEnd,
        initialDate: initialDate,
        initialMinute: initialMinute,
        initialOneOff: oneOff || recordIntake != null,
        recordIntake: recordIntake != null,
        medicationName: medication.name,
      ),
    );
    if (draft == null || !context.mounted) return null;
    if (recordIntake != null) {
      final intake = await recordIntake.recordUnscheduled(
        medicationId: id,
        date: draft.startsOn,
        minutesAfterMidnight: draft.minutesAfterMidnight,
      );
      return intake;
    }
    final scheduleId = await medications.saveSchedule(
      medicationId: id,
      replacesScheduleId: schedule?.id,
      recurrence: draft.recurrence,
      minutesAfterMidnight: draft.minutesAfterMidnight,
      startsOn: draft.startsOn,
      endsBefore: draft.endsBefore,
      label: draft.label,
    );
    return (scheduleId: scheduleId, scheduledDate: draft.startsOn);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.saveError)));
    }
    return null;
  }
}

class _MedicationPicker extends StatefulWidget {
  const _MedicationPicker({required this.medications});

  final MedicationRepository medications;

  @override
  State<_MedicationPicker> createState() => _MedicationPickerState();
}

class _MedicationPickerState extends State<_MedicationPicker> {
  late final _rows = widget.medications.watchMedications();
  bool _saving = false;

  Future<void> _create() async {
    final draft = await editMedication(context);
    if (draft == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final id = await widget.medications.createMedication(
        name: draft.name,
        dosage: draft.dosage,
      );
      if (mounted) Navigator.pop(context, id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l10n.saveError)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .65,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Text(
            context.l10n.chooseMedication,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Expanded(
          child: StreamBuilder(
            stream: _rows,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(child: Text(context.l10n.loadError));
              }
              final rows = snapshot.data;
              if (rows == null) {
                return const Center(child: CircularProgressIndicator());
              }
              final active = rows.where((row) => row.isActive).toList();
              if (active.isEmpty) {
                return Center(child: Text(context.l10n.noActiveMedications));
              }
              return ListView.builder(
                itemCount: active.length,
                itemBuilder: (context, index) {
                  final medication = active[index];
                  return ListTile(
                    leading: const Icon(Icons.medication_outlined),
                    title: Text(medication.name),
                    subtitle: medication.dosage == null
                        ? null
                        : Text(medication.dosage!),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _saving
                        ? null
                        : () => Navigator.pop(context, medication.id),
                  );
                },
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: OutlinedButton.icon(
            onPressed: _saving ? null : _create,
            icon: const Icon(Icons.add),
            label: Text(context.l10n.addMedication),
          ),
        ),
      ],
    ),
  );
}
