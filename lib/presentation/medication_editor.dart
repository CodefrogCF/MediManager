import 'package:flutter/material.dart';

import '../domain/medication.dart';
import 'labels.dart';

typedef MedicationDraft = ({String name, String? dosage});

Future<MedicationDraft?> editMedication(
  BuildContext context, [
  Medication? medication,
]) {
  final key = GlobalKey<FormState>();
  var name = '';
  String? dosage;
  return showDialog<MedicationDraft>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(
        medication == null
            ? context.l10n.addMedication
            : context.l10n.editMedication,
      ),
      content: Form(
        key: key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: medication?.name,
              decoration: InputDecoration(labelText: context.l10n.name),
              autofocus: true,
              textInputAction: TextInputAction.next,
              validator: (value) => value == null || value.trim().isEmpty
                  ? context.l10n.nameRequired
                  : null,
              onSaved: (value) => name = value!,
            ),
            TextFormField(
              initialValue: medication?.dosage,
              decoration: InputDecoration(labelText: context.l10n.dosage),
              onSaved: (value) => dosage = value,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            final form = key.currentState!;
            if (!form.validate()) return;
            form.save();
            Navigator.pop<MedicationDraft>(context, (
              name: name,
              dosage: dosage,
            ));
          },
          child: Text(context.l10n.save),
        ),
      ],
    ),
  );
}
