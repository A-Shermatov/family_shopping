import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';

/// Date of a new expense or income: «Сегодня» by default, a tap opens the calendar (up to a year back).
/// [value] `null` means today (now).
class RecordDateChip extends StatelessWidget {
  const RecordDateChip({super.key, required this.value, required this.onChanged});

  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: value ?? now,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now,
      helpText: 'Дата',
    );
    if (picked == null || !context.mounted) return;
    onChanged(recordDateFromPick(picked, DateTime.now()));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = value != null;
    return ActionChip(
      avatar: Icon(Icons.event_outlined, size: 18, color: on ? c.accInk : c.text),
      label: Text(recordDateLabel(value, DateTime.now())),
      backgroundColor: on ? c.accSoft : null,
      side: on ? BorderSide(color: c.acc, width: 2) : null,
      tooltip: 'Дата',
      onPressed: () => _pick(context),
    );
  }
}
