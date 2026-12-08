import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'circles_data.dart';

/// Bottom sheet to switch between circles or add another one.
Future<void> showCircleSwitcher(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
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
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    tileColor: circle.id == current?.id ? c.accSoft : null,
                    leading: Avatar(letter: circle.name.isEmpty ? '?' : String.fromCharCode(circle.name.runes.first), seed: circle.id),
                    title: Text(circle.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text('${circle.membersCount} уч. · ${_role(circle.role)}'),
                    trailing: circle.id == current?.id ? Icon(Icons.check_rounded, color: c.accInk) : null,
                    onTap: () {
                      ref.read(currentCircleIdProvider.notifier).select(circle.id);
                      Navigator.pop(ctx);
                    },
                  ),
                const SizedBox(height: 4),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
