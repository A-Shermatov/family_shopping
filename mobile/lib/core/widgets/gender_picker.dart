import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/grammar.dart';

/// Optional gender, so texts about the person read «добавил» or «добавила».
/// [value] is 'male', 'female' or null («Не указан»).
class GenderPicker extends StatelessWidget {
  const GenderPicker({super.key, required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Пол (необязательно)', style: TextStyle(color: c.muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: [for (final (v, label) in genderOptions) ButtonSegment(value: v ?? '', label: Text(label))],
          selected: {value ?? ''},
          showSelectedIcon: false,
          onSelectionChanged: (s) => onChanged(s.first.isEmpty ? null : s.first),
        ),
        const SizedBox(height: 4),
        Text('Чтобы в приложении писать «добавил» или «добавила»', style: TextStyle(color: c.muted, fontSize: 12)),
      ],
    );
  }
}
