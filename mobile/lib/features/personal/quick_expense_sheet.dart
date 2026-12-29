import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../circles/circles_data.dart';
import '../expenses/expenses_data.dart';
import '../items/items_data.dart';
import 'category_editor.dart';
import 'personal_data.dart';
import 'record_date_chip.dart';

/// «Новый расход»: сумма, куда (Моё / семья), категория — новую можно создать тут же, дата.
Future<void> showQuickExpense(BuildContext context, {Circle? circle}) {
  return showAppSheet<void>(context, title: 'Новый расход', builder: (_) => _QuickExpenseForm(initial: circle));
}

class _QuickExpenseForm extends ConsumerStatefulWidget {
  const _QuickExpenseForm({this.initial});

  final Circle? initial;

  @override
  ConsumerState<_QuickExpenseForm> createState() => _QuickExpenseFormState();
}

class _QuickExpenseFormState extends ConsumerState<_QuickExpenseForm> {
  String _amount = '0';
  final _note = TextEditingController();
  int? _circleId;
  int? _categoryId;
  bool _newCategory = false;
  bool _quickButton = false;
  DateTime? _spentAt; // null — now

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _press(String key) {
    setState(() => _amount = applyAmountKey(_amount, key));
  }

  Future<void> _save(Circle circle, List<Category> categories) async {
    final amount = moneyForApi(_amount);
    if (amount == null || (parseMoney(amount) ?? 0) <= 0) throw const ApiError('validation', 'Введите сумму');
    final category = categories.where((c) => c.id == _categoryId).firstOrNull;
    final note = _note.text.trim();
    final repo = ref.read(personalRepositoryProvider);
    await repo.addExpense(circle.id, {
      'amount': amount,
      'category_id': _categoryId,
      'title': note.isNotEmpty ? note : category?.name,
      if (_spentAt != null) 'spent_at': _spentAt!.toUtc().toIso8601String(),
    });
    if (_quickButton && category != null) {
      await repo.createQuickButton(circle.id, title: category.name, amount: amount, categoryId: category.id);
      ref.invalidate(quickButtonsProvider(circle.id));
    }
    ref.invalidate(recentExpensesProvider(circle.id));
    ref.read(personalFeedIncomesProvider.notifier).state = false; // show where it went
    ref.invalidate(incomeBalanceProvider(circle.id));
    ref.invalidate(spendingProvider);
    ref.invalidate(reportSummaryProvider);
    ref.invalidate(expensesListProvider);
    if (mounted) Navigator.of(context).pop();
    showMessage('Записано: ${formatMoney(amount, compact: true)} ${currencyLabel(circle.currency)}'
        '${category != null ? ' · ${category.name}' : ''}${circle.isPersonal ? '' : ' · ${circle.name}'}');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final b = Theme.of(context).brightness;
    final circles = ref.watch(circlesProvider).valueOrNull ?? const <Circle>[];
    final circle = circles.where((x) => x.id == _circleId).firstOrNull ??
        circles.where((x) => x.id == widget.initial?.id).firstOrNull ??
        circles.where((x) => x.isPersonal).firstOrNull ??
        widget.initial;
    if (circle == null) return const SizedBox(height: 120, child: LoadingView());
    final categories = ref.watch(categoriesProvider(circle.id)).valueOrNull ?? const <Category>[];
    final cur = currencyLabel(circle.currency);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Center(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: _amount, style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w800, letterSpacing: -1)),
              TextSpan(text: ' $cur', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.muted)),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        if (circles.length > 1) ...[
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: circles.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final x = circles[i];
                return ChoicePill(
                  label: x.isPersonal ? 'Моё' : x.name,
                  selected: x.id == circle.id,
                  onTap: () => setState(() {
                    _circleId = x.id;
                    _categoryId = null;
                    _newCategory = false;
                  }),
                );
              },
            ),
          ),
          if (!circle.isPersonal)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                'Попадёт в отчёты «${circle.name}»; оплатили вы.',
                style: TextStyle(color: c.carryInk, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          const SizedBox(height: 12),
        ],
        if (_newCategory)
          CategoryEditor(
            currency: circle.currency,
            saveLabel: 'Создать и выбрать',
            offerQuickButton: true,
            onCancel: () => setState(() => _newCategory = false),
            onSave: (body, quick) async {
              final created = await ref.read(personalRepositoryProvider).createCategory(circle.id, body);
              ref.invalidate(categoriesProvider(circle.id));
              setState(() {
                _categoryId = created.id;
                _quickButton = quick;
                _newCategory = false;
              });
            },
          )
        else ...[
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final cat in categories)
                Builder(builder: (context) {
                  final s = categoryStyle(cat.icon, cat.color, b);
                  final on = cat.id == _categoryId;
                  return ActionChip(
                    avatar: CircleAvatar(backgroundColor: s.bg, child: Icon(categoryIcon(cat.icon), size: 15, color: s.fg)),
                    label: Text(cat.name),
                    backgroundColor: on ? c.accSoft : c.card,
                    side: BorderSide(color: on ? c.acc : Colors.transparent, width: 2),
                    onPressed: () => setState(() => _categoryId = on ? null : cat.id),
                  );
                }),
              ActionChip(
                avatar: Icon(Icons.add_rounded, size: 18, color: c.accInk),
                label: Text('Новая', style: TextStyle(color: c.accInk, fontWeight: FontWeight.w800)),
                backgroundColor: Colors.transparent,
                side: BorderSide(color: c.line, width: 1.5),
                onPressed: () => setState(() => _newCategory = true),
              ),
            ],
          ),
          if (_quickButton)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text('После записи появится быстрая кнопка', style: TextStyle(color: c.accInk, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _note,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Комментарий', hintText: 'Где, что именно — необязательно'),
                ),
              ),
              const SizedBox(width: 8),
              RecordDateChip(value: _spentAt, onChanged: (d) => setState(() => _spentAt = d)),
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
          BusyButton(
            label: 'Записать · $_amount $cur',
            onPressed: () => _save(circle, categories),
          ),
        ],
      ],
    );
  }
}
