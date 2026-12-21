import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../circles/circles_data.dart';
import 'family_data.dart';

/// Owner: monthly budget and «кто кому должен».
Future<void> showCircleSettings(BuildContext context, Circle circle) {
  return showAppSheet<void>(context, title: 'Настройки круга', builder: (_) => _CircleSettingsForm(circle: circle));
}

class _CircleSettingsForm extends ConsumerStatefulWidget {
  const _CircleSettingsForm({required this.circle});

  final Circle circle;

  @override
  ConsumerState<_CircleSettingsForm> createState() => _CircleSettingsFormState();
}

class _CircleSettingsFormState extends ConsumerState<_CircleSettingsForm> {
  late final _budget = TextEditingController(text: formatMoney(widget.circle.monthlyBudget, compact: true));
  late bool _balances = widget.circle.trackBalances;

  @override
  void dispose() {
    _budget.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final budget = moneyForApi(_budget.text);
    await ref.read(familyRepositoryProvider).updateCircle(widget.circle.id, {
      'monthly_budget': budget == null || (parseMoney(budget) ?? 0) <= 0 ? null : budget,
      'track_balances': _balances,
    });
    ref.invalidate(circlesProvider);
    ref.invalidate(budgetProvider(widget.circle.id));
    ref.invalidate(balancesProvider(widget.circle.id));
    if (mounted) Navigator.of(context).pop();
    showMessage('Сохранено');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _budget,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: InputDecoration(
            labelText: 'Бюджет на месяц, ${currencyLabel(widget.circle.currency)}',
            hintText: 'Пусто — без бюджета',
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Text(
            'Прогресс виден в «Отчётах». При 80% и 100% придёт уведомление тем, кто видит отчёты.',
            style: TextStyle(color: c.muted, fontSize: 12),
          ),
        ),
        if (!widget.circle.isPersonal) ...[
        const SizedBox(height: 14),
        Material(
          color: c.sunk,
          borderRadius: BorderRadius.circular(context.shape.cardLike(16)),
          child: SwitchListTile(
            value: _balances,
            onChanged: (v) => setState(() => _balances = v),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
            title: const Text('Кто кому должен', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('Общие расходы делятся поровну между участниками', style: TextStyle(color: c.muted, fontSize: 12)),
          ),
        ),
        ],
        const SizedBox(height: 16),
        BusyButton(label: 'Сохранить', onPressed: _save),
      ],
    );
  }
}
