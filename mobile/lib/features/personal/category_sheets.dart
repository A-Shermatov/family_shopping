import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../items/items_data.dart';
import 'category_editor.dart';
import 'personal_data.dart';

/// Create a category, or rename it / set its limit / remove it.
Future<void> showCategorySheet(BuildContext context, Circle circle, {Category? category}) {
  return showAppSheet<void>(
    context,
    title: category == null ? 'Новая категория' : 'Категория',
    builder: (_) => Consumer(
      builder: (ctx, ref, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          CategoryEditor(
            initial: category,
            currency: circle.currency,
            saveLabel: category == null ? 'Создать' : 'Сохранить',
            onSave: (body, _) async {
              final repo = ref.read(personalRepositoryProvider);
              if (category == null) {
                await repo.createCategory(circle.id, body);
              } else {
                await repo.updateCategory(circle.id, category.id, body);
              }
              ref.invalidate(categoriesProvider(circle.id));
              ref.invalidate(spendingProvider);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
          ),
          if (category != null && !category.isGlobal)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: ctx.colors.danger, minimumSize: const Size.fromHeight(48)),
              onPressed: () async {
                if (!await confirm(ctx, title: 'Убрать «${category.name}»?', text: 'Старые расходы останутся.', ok: 'Убрать', danger: true)) return;
                try {
                  await ref.read(personalRepositoryProvider).archiveCategory(circle.id, category.id);
                  ref.invalidate(categoriesProvider(circle.id));
                  ref.invalidate(spendingProvider);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } catch (e) {
                  showError(e);
                }
              },
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Убрать категорию'),
            ),
        ],
      ),
    ),
  );
}

/// From the report: open a category of «Моё» by id.
Future<void> editCategoryById(BuildContext context, WidgetRef ref, Circle circle, int id) async {
  try {
    final categories = await ref.read(categoriesProvider(circle.id).future);
    final category = categories.where((c) => c.id == id).firstOrNull;
    if (category != null && context.mounted) await showCategorySheet(context, circle, category: category);
  } catch (e) {
    showError(e);
  }
}
