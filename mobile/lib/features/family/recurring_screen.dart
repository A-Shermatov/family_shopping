import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/ui_remote/ui_bundle.dart';
import '../circles/circles_data.dart';
import 'family_data.dart';

/// «Повторяющиеся покупки и платежи»: pause, change the period, delete.
class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  Future<void> _run(WidgetRef ref, int circleId, Future<void> Function() action) async {
    try {
      await action();
      ref.invalidate(recurringProvider(circleId));
    } catch (e) {
      showError(e);
    }
  }

  Future<void> _actions(BuildContext context, WidgetRef ref, Circle circle, RecurringRule r) async {
    final repo = ref.read(familyRepositoryProvider);
    final action = await showMenuSheet<String>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: Text(r.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)), subtitle: Text(r.periodText)),
          for (final (period, label) in const [('day', 'Каждый день'), ('week', 'Каждую неделю'), ('month', 'Каждый месяц')])
            ListTile(
              leading: Icon(r.period == period && r.everyN == 1 ? Icons.radio_button_checked : Icons.radio_button_off),
              title: Text(label),
              onTap: () => Navigator.pop(ctx, 'period:$period'),
            ),
          ListTile(
            leading: const Icon(Icons.today_outlined),
            title: const Text('Добавить в список сегодня'),
            onTap: () => Navigator.pop(ctx, 'now'),
          ),
          ListTile(
            leading: Icon(Icons.delete_outline, color: context.colors.danger),
            title: Text('Больше не повторять', style: TextStyle(color: context.colors.danger)),
            onTap: () => Navigator.pop(ctx, 'delete'),
          ),
        ],
      ),
    );
    if (action == null) return;
    if (action.startsWith('period:')) {
      await _run(ref, circle.id, () => repo.updateRecurring(circle.id, r.id, {'period': action.substring(7), 'every_n': 1}));
    } else if (action == 'now') {
      final today = DateTime.now();
      final day = '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
      await _run(ref, circle.id, () => repo.updateRecurring(circle.id, r.id, {'next_run_on': day, 'is_active': true}));
      showMessage('Появится в списке в течение минуты');
    } else if (action == 'delete') {
      await _run(ref, circle.id, () => repo.deleteRecurring(circle.id, r.id));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final circle = ref.watch(circleProvider);
    final async = ref.watch(recurringProvider(circle.id));
    return Scaffold(
      appBar: AppBar(title: const Text('Повторяющиеся')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(recurringProvider(circle.id).future),
        child: async.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(recurringProvider(circle.id))),
          data: (rules) => ListView(
            padding: EdgeInsets.fromLTRB(16, 8, 16, bottomClearance(context) + 32),
            children: [
              Text(
                'Хлеб каждый день, интернет раз в месяц… Позиция сама появляется в списке в нужный день, '
                'если прошлая уже куплена. Добавить: «+» → заявка → «Повторять».',
                style: TextStyle(color: c.muted),
              ),
              const SizedBox(height: 12),
              if (rules.isEmpty)
                EmptyView(
                  icon: Icons.event_repeat_rounded,
                  title: uiText(ref, 'recurring.empty_title', 'Пока ничего не повторяется'),
                  subtitle: uiText(ref, 'recurring.empty_text', 'Выберите «Повторять» при добавлении'),
                )
              else
                CardBox(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (final r in rules)
                        ListTile(
                          onTap: r.canEdit ? () => _actions(context, ref, circle, r) : null,
                          leading: Icon(r.itemType == 'service' ? Icons.receipt_long_outlined : Icons.event_repeat_rounded,
                              color: r.isActive ? c.accInk : c.muted),
                          title: Text(r.title, style: TextStyle(fontWeight: FontWeight.w800, color: r.isActive ? c.text : c.muted)),
                          subtitle: Text(
                            [
                              r.periodText,
                              if (r.isActive) 'следующий раз ${formatDay(r.nextRunOn)}' else 'на паузе',
                              if (r.personal) 'себе',
                              if (r.price != null || r.unitPrice != null)
                                '${formatMoney(r.unitPrice ?? r.price, compact: true)} ${currencyLabel(circle.currency)}${r.unitPrice != null ? ' за ед.' : ''}',
                            ].join(' · '),
                            style: TextStyle(color: c.muted, fontSize: 12.5),
                          ),
                          trailing: r.canEdit
                              ? Switch(
                                  value: r.isActive,
                                  onChanged: (v) => _run(
                                    ref,
                                    circle.id,
                                    () => ref.read(familyRepositoryProvider).updateRecurring(circle.id, r.id, {'is_active': v}),
                                  ),
                                )
                              : null,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
