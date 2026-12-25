import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/utils/grammar.dart';
import '../../core/widgets/common.dart';
import '../../core/ui_remote/ui_bundle.dart';
import '../auth/auth_controller.dart';
import '../circles/circles_data.dart';
import 'add_item_sheet.dart';
import 'day_groups.dart';
import 'item_details_sheet.dart';
import 'item_tile.dart';
import 'items_data.dart';

/// «Мой список»: items I took from the shared lists plus my own wishes — of all my
/// family circles in one list, so a trip to the shop covers every circle at once.
class MyListScreen extends ConsumerWidget {
  const MyListScreen({super.key});

  Future<void> _release(WidgetRef ref, MyEntry e) async {
    final item = e.item;
    try {
      await ref.read(itemsRepositoryProvider).release(e.circle.id, [item.id]);
      invalidateItems(ref, e.circle.id);
      showMessage(item.isPersonal ? '«${item.title}» перенесено в общий список' : '«${item.title}» вернулось в общий список');
    } catch (err) {
      showError(err);
    }
  }

  /// «Себе»: with several circles, first which circle the wish belongs to.
  Future<void> _addOwn(BuildContext context, List<Circle> families, Circle current) async {
    var circle = families.isEmpty ? current : families.firstWhere((x) => x.id == current.id, orElse: () => families.first);
    if (families.length > 1) {
      final picked = await pickCircle(context, families, title: 'Себе в список — какой круг?', selectedId: circle.id);
      if (picked == null) return;
      circle = picked;
    }
    if (context.mounted) await showItemSheet(context, circle, personal: true);
  }

  Future<void> _refresh(WidgetRef ref, List<Circle> families) async {
    for (final c in families) {
      ref.invalidate(myItemsProvider(c.id));
    }
    await ref.read(myAllItemsProvider.future);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final circle = ref.watch(circleProvider);
    final families = ref.watch(familyCirclesProvider).valueOrNull ?? [circle];
    final async = ref.watch(myAllItemsProvider);
    final entries = async.valueOrNull ?? const <MyEntry>[];
    final assigned = entries.where((e) => e.item.status == 'assigned').toList()..sort((a, b) => byNewest(a.item, b.item));
    final taken = [for (final e in assigned) if (!e.item.isPersonal) e];
    final own = [for (final e in assigned) if (e.item.isPersonal) e];
    final all = [...taken, ...own];
    // Several circles: each line says whose it is.
    final showCircle = families.length > 1;
    final currencies = {for (final e in all) e.circle.currency};
    final currency = currencies.length == 1 ? currencies.first : (all.isEmpty ? circle.currency : null);
    final sum = all.fold<double>(0, (s, e) => s + (parseMoney(e.item.price) ?? 0));
    final myGender = ref.watch(authControllerProvider).valueOrNull?.gender;
    final bought = pastVerb('купил', myGender);
    final boughtCap = pastVerb('Купил', myGender);
    final urgent = all.where((e) => e.item.isUrgent).length;

    Widget releaseButton(MyEntry e) => IconButton.filledTonal(
          tooltip: e.item.isPersonal ? 'Перенести в общий список' : 'Вернуть в общий список',
          style: IconButton.styleFrom(backgroundColor: c.sunk, foregroundColor: c.text),
          onPressed: () => _release(ref, e),
          icon: Icon(e.item.isPersonal ? Icons.group_add_outlined : Icons.undo_rounded, size: 19),
        );

    Widget tile(MyEntry e, {bool editable = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ItemTile(
            item: e.item,
            currency: e.circle.currency,
            subtitle: showCircle ? myListMeta(e) : null,
            onTap: () => showItemDetails(context, e.circle, e.item),
            onLongPress: editable ? () => showItemSheet(context, e.circle, item: e.item) : null,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (e.item.price != null)
                Text('${formatMoney(e.item.price, compact: true)} ', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
              releaseButton(e),
            ]),
          ),
        );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            RefreshIndicator(
              onRefresh: () => _refresh(ref, families),
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 18, 16, bottomClearance(context) + 100),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Expanded(
                        child: Text('Мой список', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.4)),
                      ),
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: c.accSoft,
                          foregroundColor: c.accInk,
                          minimumSize: const Size(0, 42),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () => _addOwn(context, families, circle),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Себе', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  if (all.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        [
                          '${all.length} ${plural(all.length, 'позиция', 'позиции', 'позиций')}',
                          if (urgent > 0) '$urgent срочно',
                        ].join(' · '),
                        style: TextStyle(color: urgent > 0 ? c.warnInk : c.muted, fontWeight: FontWeight.w700),
                      ),
                    ),
                  const SizedBox(height: 6),
                  if (async.hasError && entries.isEmpty)
                    ErrorView(error: async.error!, onRetry: () => _refresh(ref, families))
                  else if (async.isLoading && entries.isEmpty)
                    const Padding(padding: EdgeInsets.only(top: 60), child: LoadingView())
                  else if (all.isEmpty)
                    EmptyView(
                      icon: Icons.shopping_bag_outlined,
                      title: uiText(ref, 'my_list.empty_title', 'Здесь пусто'),
                      subtitle: uiText(ref, 'my_list.empty_text',
                          'Отметьте позиции в общем списке и нажмите «Взять в работу» или добавьте что-то себе'),
                    )
                  else ...[
                    if (taken.isNotEmpty) ...[
                      const SectionLabel('Из общего списка'),
                      for (final e in taken) tile(e),
                    ],
                    if (own.isNotEmpty) ...[
                      const SectionLabel('Мои хотелки'),
                      for (final e in own) tile(e, editable: true),
                    ],
                  ],
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: bottomClearance(context) + 12,
              child: FilledButton.icon(
                onPressed: () => context.push('/checkout'),
                icon: const Icon(Icons.check_rounded),
                label: Text(
                  all.isEmpty
                      ? '$boughtCap без заявки — внести расход'
                      : sum > 0 && currency != null
                          ? 'Я $bought — оформить · ≈ ${formatMoney(sum, compact: true)} ${currencyLabel(currency)}'
                          : 'Я $bought — оформить расход',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The line under an item's title in «Мой список» when there are several circles:
/// the usual details plus the circle's name.
String myListMeta(MyEntry e) => [
      if (e.item.amountText.isNotEmpty) e.item.amountText,
      if (e.item.isService) 'услуга',
      if (e.item.createdBy != null && !e.item.isPersonal) e.item.createdBy!.displayName,
      e.circle.name,
    ].join(' · ');

/// A list of circles to choose one from (none chosen: null).
Future<Circle?> pickCircle(BuildContext context, List<Circle> circles, {required String title, int? selectedId}) {
  return showMenuSheet<Circle>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
          child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
        for (final circle in circles)
          ListTile(
            leading: const Icon(Icons.group_outlined),
            title: Text(circle.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(currencyLabel(circle.currency)),
            trailing: circle.id == selectedId ? const Icon(Icons.check_rounded) : null,
            onTap: () => Navigator.pop(ctx, circle),
          ),
      ],
    ),
  );
}
