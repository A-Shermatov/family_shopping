import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/utils/grammar.dart';
import '../../core/widgets/common.dart';
import '../auth/auth_controller.dart';
import '../circles/circles_data.dart';
import 'family_data.dart';

/// «Кто кому должен»: shared expenses split equally, plus money handed back.
class BalancesScreen extends ConsumerWidget {
  const BalancesScreen({super.key});

  Future<void> _settle(
    BuildContext context,
    WidgetRef ref,
    Circle circle, {
    required int fromId,
    required int toId,
    required String amount,
    required String text,
  }) async {
    if (!await confirm(context, title: text, ok: 'Записать')) return;
    try {
      await ref.read(familyRepositoryProvider).settle(circle.id, fromUserId: fromId, toUserId: toId, amount: amount);
      ref.invalidate(balancesProvider(circle.id));
      showMessage('Записано');
    } catch (e) {
      showError(e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final circle = ref.watch(circleProvider);
    final me = ref.watch(authControllerProvider).valueOrNull;
    final async = ref.watch(balancesProvider(circle.id));
    final cur = currencyLabel(circle.currency);

    return Scaffold(
      appBar: AppBar(title: const Text('Кто кому должен')),
      floatingActionButton: (async.valueOrNull?.enabled ?? false)
          ? FloatingActionButton.extended(
              onPressed: () => showSettleSheet(context, circle),
              icon: const Icon(Icons.swap_horiz_rounded),
              label: const Text('Записать перевод'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(balancesProvider(circle.id).future),
        child: async.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(balancesProvider(circle.id))),
          data: (b) => ListView(
            padding: EdgeInsets.fromLTRB(16, 8, 16, bottomClearance(context) + 90),
            children: [
              if (!b.enabled) ...[
                Text(
                  'Когда включено, каждый «общий» расход делится поровну между участниками круга, '
                  'а приложение подсказывает, кто кому сколько должен вернуть.',
                  style: TextStyle(color: c.muted),
                ),
                const SizedBox(height: 16),
                if (circle.isOwner)
                  BusyButton(
                    label: 'Включить для круга',
                    onPressed: () async {
                      await ref.read(familyRepositoryProvider).updateCircle(circle.id, {'track_balances': true});
                      ref.invalidate(circlesProvider);
                      ref.invalidate(balancesProvider(circle.id));
                    },
                  )
                else
                  Text('Включить может владелец круга.', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700)),
              ] else ...[
                Text(
                  'Общие расходы делятся поровну между участниками. Расход «только для себя» отмечается на кассе.',
                  style: TextStyle(color: c.muted, fontSize: 12.5),
                ),
                const SectionLabel('Баланс'),
                CardBox(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (final (person, amount) in b.balances)
                        ListTile(
                          leading: Avatar(letter: person?.initial ?? '?', size: 36, seed: person?.id ?? 0),
                          title: Text(
                            person?.id == me?.id ? '${person?.displayName ?? ''} (вы)' : person?.displayName ?? 'Бывший участник',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            (parseMoney(amount) ?? 0).abs() < 0.01
                                ? 'в расчёте'
                                : (parseMoney(amount) ?? 0) > 0
                                    ? 'ему должны'
                                    : 'должен',
                            style: TextStyle(color: c.muted, fontSize: 12.5),
                          ),
                          trailing: Text(
                            '${(parseMoney(amount) ?? 0) > 0 ? '+' : ''}${formatMoney(amount)} $cur',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: (parseMoney(amount) ?? 0) < -0.005 ? c.danger : c.text,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SectionLabel('Как рассчитаться'),
                if (b.transfers.isEmpty)
                  CardBox(color: c.accSoft, child: Text('Все в расчёте 🎉', style: TextStyle(color: c.accInk, fontWeight: FontWeight.w800)))
                else
                  CardBox(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (final t in b.transfers)
                          ListTile(
                            title: Text(
                              '${t.from?.displayName ?? '?'} → ${t.to?.displayName ?? '?'}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text('${formatMoney(t.amount)} $cur', style: TextStyle(color: c.muted)),
                            trailing: t.from == null || t.to == null || me == null
                                ? null
                                : t.from!.id == me.id
                                    ? TextButton(
                                        onPressed: () => _settle(context, ref, circle,
                                            fromId: me.id, toId: t.to!.id, amount: t.amount, text: 'Вы отдали ${t.to!.displayName} ${formatMoney(t.amount)} $cur?'),
                                        child: Text('Я ${me.past('отдал')}'),
                                      )
                                    : t.to!.id == me.id
                                        ? TextButton(
                                            onPressed: () => _settle(context, ref, circle,
                                                fromId: t.from!.id, toId: me.id, amount: t.amount, text: '${t.from!.displayName} ${t.from!.past('отдал')} вам ${formatMoney(t.amount)} $cur?'),
                                            child: const Text('Мне отдали'),
                                          )
                                        : null,
                          ),
                      ],
                    ),
                  ),
                if (b.settlements.isNotEmpty) ...[
                  const SectionLabel('История переводов'),
                  CardBox(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (final s in b.settlements)
                          ListTile(
                            title: Text('${s.from?.displayName ?? '?'} → ${s.to?.displayName ?? '?'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(
                              [formatDay(s.createdAt), if (s.note != null) s.note!].join(' · '),
                              style: TextStyle(color: c.muted, fontSize: 12.5),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('${formatMoney(s.amount)} $cur', style: const TextStyle(fontWeight: FontWeight.w800)),
                                if (s.canDelete)
                                  IconButton(
                                    tooltip: 'Удалить запись',
                                    icon: Icon(Icons.close_rounded, size: 18, color: c.muted),
                                    onPressed: () async {
                                      if (!await confirm(context, title: 'Удалить запись о переводе?', ok: 'Удалить', danger: true)) return;
                                      try {
                                        await ref.read(familyRepositoryProvider).deleteSettlement(circle.id, s.id);
                                        ref.invalidate(balancesProvider(circle.id));
                                      } catch (e) {
                                        showError(e);
                                      }
                                    },
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// «Записать перевод»: I gave someone money, or someone gave it to me.
Future<void> showSettleSheet(BuildContext context, Circle circle) {
  return showAppSheet<void>(context, title: 'Записать перевод', builder: (_) => _SettleForm(circle: circle));
}

class _SettleForm extends ConsumerStatefulWidget {
  const _SettleForm({required this.circle});

  final Circle circle;

  @override
  ConsumerState<_SettleForm> createState() => _SettleFormState();
}

class _SettleFormState extends ConsumerState<_SettleForm> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  bool _iGave = true;
  int? _other;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final me = ref.read(authControllerProvider).valueOrNull;
    final amount = moneyForApi(_amount.text);
    if (me == null) return;
    if (_other == null) throw const ApiError('validation', 'Выберите участника');
    if (amount == null || (parseMoney(amount) ?? 0) <= 0) throw const ApiError('validation', 'Введите сумму');
    await ref.read(familyRepositoryProvider).settle(
          widget.circle.id,
          fromUserId: _iGave ? me.id : _other,
          toUserId: _iGave ? _other! : me.id,
          amount: amount,
          note: _note.text.trim(),
        );
    ref.invalidate(balancesProvider(widget.circle.id));
    if (mounted) Navigator.of(context).pop();
    showMessage('Записано');
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authControllerProvider).valueOrNull;
    final members = (ref.watch(membersProvider(widget.circle.id)).valueOrNull ?? const <Member>[])
        .where((m) => m.user.id != me?.id)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: true, label: Text('Я ${pastVerb('отдал', me?.gender)}')),
            const ButtonSegment(value: false, label: Text('Мне отдали')),
          ],
          selected: {_iGave},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _iGave = s.first),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<int>(
          initialValue: _other,
          decoration: InputDecoration(labelText: _iGave ? 'Кому' : 'Кто'),
          items: [for (final m in members) DropdownMenuItem(value: m.user.id, child: Text(m.user.displayName))],
          onChanged: (v) => setState(() => _other = v),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: InputDecoration(labelText: 'Сумма, ${currencyLabel(widget.circle.currency)}'),
        ),
        const SizedBox(height: 10),
        TextField(controller: _note, decoration: const InputDecoration(labelText: 'Комментарий', hintText: 'Необязательно')),
        const SizedBox(height: 16),
        BusyButton(label: 'Записать', onPressed: _save),
      ],
    );
  }
}
