import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../items/items_data.dart';
import 'personal_data.dart';

/// «Быстро»: one tap records the expense.
class QuickButtonsGrid extends ConsumerWidget {
  const QuickButtonsGrid({super.key, required this.circle});

  final Circle circle;

  Future<void> _use(WidgetRef ref, QuickButton q) async {
    try {
      await ref.read(personalRepositoryProvider).useQuickButton(circle.id, q.id);
      HapticFeedback.lightImpact();
      ref.invalidate(recentExpensesProvider(circle.id));
      ref.read(personalFeedIncomesProvider.notifier).state = false;
      ref.invalidate(incomeBalanceProvider(circle.id));
      ref.invalidate(spendingProvider);
      showMessage('Записано: ${q.title} · ${formatMoney(q.amount, compact: true)} ${currencyLabel(circle.currency)}');
    } catch (e) {
      showError(e);
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, QuickButton q) async {
    if (!await confirm(context, title: 'Убрать кнопку «${q.title}»?', text: 'Записанные расходы останутся.', ok: 'Убрать')) return;
    try {
      await ref.read(personalRepositoryProvider).deleteQuickButton(circle.id, q.id);
      ref.invalidate(quickButtonsProvider(circle.id));
    } catch (e) {
      showError(e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final b = Theme.of(context).brightness;
    final buttons = ref.watch(quickButtonsProvider(circle.id)).valueOrNull ?? const <QuickButton>[];
    final categories = {
      for (final cat in ref.watch(categoriesProvider(circle.id)).valueOrNull ?? const <Category>[]) cat.id: cat,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              const Text('Быстро', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const Spacer(),
              Text(buttons.isEmpty ? 'расход в одно касание' : 'удерживайте, чтобы убрать',
                  style: TextStyle(color: c.muted, fontSize: 12, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.92,
          children: [
            for (final q in buttons)
              Builder(builder: (context) {
                final cat = categories[q.categoryId];
                final s = categoryStyle(cat?.icon, cat?.color, b);
                return Semantics(
                  button: true,
                  label: 'Записать ${q.title}, ${formatMoney(q.amount, compact: true)} ${currencyLabel(circle.currency)}',
                  child: Material(
                    color: c.card,
                    borderRadius: BorderRadius.circular(context.shape.cardLike(18)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(context.shape.cardLike(18)),
                      onTap: () => _use(ref, q),
                      onLongPress: () => _remove(context, ref, q),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(color: s.bg, borderRadius: BorderRadius.circular(11)),
                              child: Icon(categoryIcon(cat?.icon), color: s.fg, size: 19),
                            ),
                            const SizedBox(height: 5),
                            Text(q.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                            Text('${formatMoney(q.amount, compact: true)} ${currencyLabel(circle.currency)}',
                                style: TextStyle(fontSize: 11.5, color: c.muted, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            if (buttons.length < 12)
              Material(
                color: Colors.transparent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.shape.cardLike(18)), side: BorderSide(color: c.line, width: 1.5)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(context.shape.cardLike(18)),
                  onTap: () => showAddQuickButton(context, circle),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_rounded, color: c.accInk),
                      const SizedBox(height: 4),
                      Text('Кнопка', style: TextStyle(color: c.accInk, fontWeight: FontWeight.w800, fontSize: 12.5)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

Future<void> showAddQuickButton(BuildContext context, Circle circle) {
  return showAppSheet<void>(context, title: 'Быстрая кнопка', builder: (_) => _AddQuickButton(circle: circle));
}

class _AddQuickButton extends ConsumerStatefulWidget {
  const _AddQuickButton({required this.circle});

  final Circle circle;

  @override
  ConsumerState<_AddQuickButton> createState() => _AddQuickButtonState();
}

class _AddQuickButtonState extends ConsumerState<_AddQuickButton> {
  final _title = TextEditingController();
  final _amount = TextEditingController();
  int? _categoryId;

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = moneyForApi(_amount.text);
    final categories = ref.read(categoriesProvider(widget.circle.id)).valueOrNull ?? const <Category>[];
    final cat = categories.where((x) => x.id == _categoryId).firstOrNull;
    final title = _title.text.trim().isNotEmpty ? _title.text.trim() : cat?.name ?? '';
    if (title.isEmpty) throw const ApiError('validation', 'Введите название или выберите категорию');
    if (amount == null || (parseMoney(amount) ?? 0) <= 0) throw const ApiError('validation', 'Введите сумму');
    await ref.read(personalRepositoryProvider).createQuickButton(widget.circle.id, title: title, amount: amount, categoryId: _categoryId);
    ref.invalidate(quickButtonsProvider(widget.circle.id));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final b = Theme.of(context).brightness;
    final categories = ref.watch(categoriesProvider(widget.circle.id)).valueOrNull ?? const <Category>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Категория', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700, fontSize: 12.5)),
        const SizedBox(height: 6),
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
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _title,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Название на кнопке', hintText: 'По умолчанию — категория'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: InputDecoration(labelText: 'Сумма, ${currencyLabel(widget.circle.currency)}'),
        ),
        const SizedBox(height: 16),
        BusyButton(label: 'Добавить кнопку', onPressed: _save),
      ],
    );
  }
}
