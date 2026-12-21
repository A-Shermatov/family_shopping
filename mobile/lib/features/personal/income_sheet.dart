import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import 'personal_data.dart';

/// «Приход» в «Моё»: сумма, откуда (зарплата, подарок, долг… — новый источник можно создать тут же), дата.
Future<void> showIncomeSheet(BuildContext context, {required Circle circle}) {
  return showAppSheet<void>(context, title: 'Приход', builder: (_) => _IncomeForm(circle: circle));
}

class _IncomeForm extends ConsumerStatefulWidget {
  const _IncomeForm({required this.circle});

  final Circle circle;

  @override
  ConsumerState<_IncomeForm> createState() => _IncomeFormState();
}

class _IncomeFormState extends ConsumerState<_IncomeForm> {
  String _amount = '0';
  final _note = TextEditingController();
  final _newSource = TextEditingController();
  int? _sourceId;
  bool _adding = false;
  DateTime? _receivedAt; // null — now

  @override
  void dispose() {
    _note.dispose();
    _newSource.dispose();
    super.dispose();
  }

  void _press(String key) {
    setState(() => _amount = applyAmountKey(_amount, key));
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _receivedAt ?? now,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now,
    );
    if (date == null || !mounted) return;
    final today = DateTime(now.year, now.month, now.day);
    setState(() => _receivedAt = date == today ? null : DateTime(date.year, date.month, date.day, 12));
  }

  Future<void> _createSource() async {
    final name = _newSource.text.trim();
    if (name.isEmpty) throw const ApiError('validation', 'Введите название');
    final created = await ref.read(personalRepositoryProvider).createIncomeSource(widget.circle.id, name);
    ref.invalidate(incomeSourcesProvider(widget.circle.id));
    _newSource.clear();
    setState(() {
      _sourceId = created.id;
      _adding = false;
    });
  }

  Future<void> _tryCreateSource() async {
    try {
      await _createSource();
    } catch (e) {
      showError(e);
    }
  }

  Future<void> _save(List<IncomeSource> sources) async {
    final circle = widget.circle;
    final amount = moneyForApi(_amount);
    if (amount == null || (parseMoney(amount) ?? 0) <= 0) throw const ApiError('validation', 'Введите сумму');
    final source = sources.where((s) => s.id == _sourceId).firstOrNull;
    final note = _note.text.trim();
    await ref.read(personalRepositoryProvider).addIncome(circle.id, {
      'amount': amount,
      'source_id': _sourceId,
      if (note.isNotEmpty) 'title': note,
      if (_receivedAt != null) 'received_at': _receivedAt!.toUtc().toIso8601String(),
    });
    ref.invalidate(recentIncomesProvider(circle.id));
    ref.invalidate(incomeBalanceProvider(circle.id));
    if (mounted) Navigator.of(context).pop();
    showMessage('Приход: +${formatMoney(amount, compact: true)} ${currencyLabel(circle.currency)}'
        '${source != null ? ' · ${source.name}' : ''}');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final b = Theme.of(context).brightness;
    final circle = widget.circle;
    final sources = ref.watch(incomeSourcesProvider(circle.id)).valueOrNull ?? const <IncomeSource>[];
    final cur = currencyLabel(circle.currency);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Center(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: '+$_amount', style: TextStyle(fontSize: 46, fontWeight: FontWeight.w800, letterSpacing: -1, color: c.accInk)),
              TextSpan(text: ' $cur', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.muted)),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        if (_adding)
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _newSource,
                  autofocus: true,
                  maxLength: 60,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Новый источник', hintText: 'Например, подработка', counterText: ''),
                  onSubmitted: (_) => _tryCreateSource(),
                ),
              ),
              IconButton(
                tooltip: 'Отмена',
                onPressed: () => setState(() => _adding = false),
                icon: const Icon(Icons.close_rounded),
              ),
              IconButton.filled(
                tooltip: 'Создать и выбрать',
                onPressed: _tryCreateSource,
                icon: const Icon(Icons.check_rounded),
              ),
            ],
          )
        else
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final s in sources)
                Builder(builder: (context) {
                  final st = categoryColors(s.icon, b);
                  final on = s.id == _sourceId;
                  return ActionChip(
                    avatar: CircleAvatar(backgroundColor: st.bg, child: Icon(categoryIcon(s.icon), size: 15, color: st.fg)),
                    label: Text(s.name),
                    backgroundColor: on ? c.accSoft : c.card,
                    side: BorderSide(color: on ? c.acc : Colors.transparent, width: 2),
                    onPressed: () => setState(() => _sourceId = on ? null : s.id),
                  );
                }),
              ActionChip(
                avatar: Icon(Icons.add_rounded, size: 18, color: c.accInk),
                label: Text('Новый', style: TextStyle(color: c.accInk, fontWeight: FontWeight.w800)),
                backgroundColor: Colors.transparent,
                side: BorderSide(color: c.line, width: 1.5),
                onPressed: () => setState(() => _adding = true),
              ),
            ],
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _note,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Комментарий', hintText: 'От кого, за что — необязательно'),
              ),
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: Icon(Icons.event_outlined, size: 18, color: c.text),
              label: Text(_receivedAt == null ? 'Сегодня' : DateFormat('d MMM', 'ru').format(_receivedAt!)),
              onPressed: _pickDate,
            ),
          ],
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.4,
          children: [
            for (final k in const ['1', '2', '3', '4', '5', '6', '7', '8', '9', ',', '0', 'del'])
              Material(
                color: c.card,
                borderRadius: BorderRadius.circular(context.shape.cardLike(16)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(context.shape.cardLike(16)),
                  onTap: () => _press(k),
                  child: Center(
                    child: k == 'del'
                        ? Icon(Icons.backspace_outlined, color: c.text, semanticLabel: 'Стереть')
                        : Text(k, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        BusyButton(label: 'Записать приход · $_amount $cur', onPressed: () => _save(sources)),
      ],
    );
  }
}
