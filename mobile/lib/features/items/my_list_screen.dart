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

/// «Мой список»: items I took from the shared list plus my own wishes.
class MyListScreen extends ConsumerWidget {
  const MyListScreen({super.key});

  Future<void> _release(WidgetRef ref, Circle circle, Item item) async {
    try {
      await ref.read(itemsRepositoryProvider).release(circle.id, [item.id]);
      invalidateItems(ref, circle.id);
      showMessage(item.isPersonal ? '«${item.title}» перенесено в общий список' : '«${item.title}» вернулось в общий список');
    } catch (e) {
      showError(e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final circle = ref.watch(circleProvider);
    final async = ref.watch(myItemsProvider(circle.id));
    final items = async.valueOrNull ?? const <Item>[];
    final taken = newestFirst(items.where((i) => i.status == 'assigned' && !i.isPersonal));
    final own = newestFirst(items.where((i) => i.status == 'assigned' && i.isPersonal));
    final all = [...taken, ...own];
    final sum = all.fold<double>(0, (s, i) => s + (parseMoney(i.price) ?? 0));
    final myGender = ref.watch(authControllerProvider).valueOrNull?.gender;
    final bought = pastVerb('купил', myGender);
    final boughtCap = pastVerb('Купил', myGender);
    final urgent = all.where((i) => i.isUrgent).length;

    Widget releaseButton(Item item) => IconButton.filledTonal(
          tooltip: item.isPersonal ? 'Перенести в общий список' : 'Вернуть в общий список',
          style: IconButton.styleFrom(backgroundColor: c.sunk, foregroundColor: c.text),
          onPressed: () => _release(ref, circle, item),
          icon: Icon(item.isPersonal ? Icons.group_add_outlined : Icons.undo_rounded, size: 19),
        );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            RefreshIndicator(
              onRefresh: () => ref.refresh(myItemsProvider(circle.id).future),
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
                        onPressed: () => showItemSheet(context, circle, personal: true),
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
                  if (async.hasError && items.isEmpty)
                    ErrorView(error: async.error!, onRetry: () => ref.invalidate(myItemsProvider(circle.id)))
                  else if (async.isLoading && items.isEmpty)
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
                      for (final item in taken)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: ItemTile(
                            item: item,
                            currency: circle.currency,
                            onTap: () => showItemDetails(context, circle, item),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              if (item.price != null)
                                Text('${formatMoney(item.price, compact: true)} ', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                              releaseButton(item),
                            ]),
                          ),
                        ),
                    ],
                    if (own.isNotEmpty) ...[
                      const SectionLabel('Мои хотелки'),
                      for (final item in own)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: ItemTile(
                            item: item,
                            currency: circle.currency,
                            onTap: () => showItemDetails(context, circle, item),
                            onLongPress: () => showItemSheet(context, circle, item: item),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              if (item.price != null)
                                Text('${formatMoney(item.price, compact: true)} ', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                              releaseButton(item),
                            ]),
                          ),
                        ),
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
                      : sum > 0
                          ? 'Я $bought — оформить · ≈ ${formatMoney(sum, compact: true)} ${currencyLabel(circle.currency)}'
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
