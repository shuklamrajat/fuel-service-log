import 'package:app_core/app_core.dart';
import 'package:flutter/material.dart';

/// A date typed the way this phone writes dates (11/02/2026 in the US), or
/// picked from the calendar button.
class DateField extends StatelessWidget {
  const DateField({super.key, required this.controller, required this.label, this.fieldKey});
  final TextEditingController controller;
  final String label;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final f = PhoneFormat.current;
    return TextFormField(
      key: fieldKey,
      controller: controller,
      keyboardType: TextInputType.datetime,
      decoration: InputDecoration(
        labelText: label,
        hintText: f.inputHint,
        errorMaxLines: 3,
        suffixIcon: DateSuffix(controller: controller, first: DateTime(1990), last: DateTime(2100), today: DateTime.now()),
      ),
      validator: (v) => f.parseInput(v ?? '') == null ? 'Use a date like ${f.input(DateTime(2026, 11, 2))}' : null,
    );
  }
}
