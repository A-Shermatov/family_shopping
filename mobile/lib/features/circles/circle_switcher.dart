import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../items/item_tile.dart' show newItemDot;
import '../personal/personal_data.dart';
import 'circles_data.dart';

/// Bottom sheet to switch between circles or add another one.
Future<void> showCircleSwitcher(BuildContext context) {
  return showMenuSheet<void>(
      context,
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final c = ctx.colors;
        final circles = ref.watch(circlesProvider).valueOrNull ?? const [];
        final current = ref.watch(currentCircleProvider).valueOrNull;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Text('Мои круги', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                ),
                for (final circle in circles)
                  ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
                    tileColor: circle.id == current?.id ? c.accSoft : null,
                    leading: circle.isPersonal
                        ? CircleAvatar(backgroundColor: c.accSoft, child: Icon(Icons.account_balance_wallet_outlined, color: c.accInk))
                        : Avatar(letter: circle.name.isEmpty ? '?' : String.fromCharCode(circle.name.runes.first), seed: circle.id),
                    title: Text(circle.isPersonal ? 'Моё' : circle.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(circle.isPersonal ? 'Личные расходы · только вы' : '${circle.membersCount} уч. · ${_role(circle.role)}'),
                    trailing: circle.newCount == 0 && circle.id != current?.id
                        ? null
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (circle.newCount > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(color: newItemDot, borderRadius: BorderRadius.circular(99)),
                                  child: Text(
                                    '${circle.newCount} ${plural(circle.newCount, 'новая', 'новые', 'новых')}',
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
                                  ),
                                ),
                              if (circle.newCount > 0 && circle.id == current?.id) const SizedBox(width: 8),
                              if (circle.id == current?.id) Icon(Icons.check_rounded, color: c.accInk),
                            ],
                          ),
                    onTap: () {
                      ref.read(currentCircleIdProvider.notifier).select(circle.id);
                      Navigator.pop(ctx);
                    },
                  ),
                if (!circles.any((x) => x.isPersonal))
                  ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
                    leading: CircleAvatar(backgroundColor: c.accSoft, child: Icon(Icons.account_balance_wallet_outlined, color: c.accInk)),
                    title: const Text('Моё — личные расходы', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: const Text('Проезд, обед, такси… видите только вы'),
                    trailing: Icon(Icons.add_rounded, color: c.accInk),
                    onTap: () async {
                      // The sheet (and its ref) is gone after pop: keep the app-wide container.
                      final container = ProviderScope.containerOf(context, listen: false);
                      Navigator.pop(ctx);
                      await _openPersonal(context, container, circles);
                    },
                  ),
                const SizedBox(height: 4),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
                  leading: Icon(Icons.add_circle_outline_rounded, color: c.accInk),
                  title: Text('Создать или вступить', style: TextStyle(color: c.accInk, fontWeight: FontWeight.w800)),
                  onTap: () {
                    Navigator.pop(ctx);
                    context.push('/circles/add');
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

String _role(String role) => switch (role) {
      'owner' => 'владелец',
      'admin' => 'администратор',
      _ => 'участник',
    };


/// Creates «Моё» — or turns a circle where the user is alone (e.g. «Личное») into it.
Future<void> _openPersonal(BuildContext context, ProviderContainer ref, List<Circle> circles) async {
  final solo = circles.where((x) => !x.isPersonal && x.isOwner && x.membersCount == 1).toList();
  int? fromId;
  if (solo.isNotEmpty) {
    final choice = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Личные расходы'),
        children: [
          for (final x in solo)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, x.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text('Сделать «${x.name}» личным (расходы сохранятся)'),
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 0),
            child: const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('Создать новое «Моё»')),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    fromId = choice == 0 ? null : choice;
  }
  try {
    final currency = circles.isNotEmpty ? circles.first.currency : 'TJS';
    final personal = await ref.read(personalRepositoryProvider).personal(currency: currency, fromCircleId: fromId);
    ref.invalidate(circlesProvider);
    await ref.read(currentCircleIdProvider.notifier).select(personal.id);
  } catch (e) {
    showError(e);
  }
}
