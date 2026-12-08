import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../circles/circles_data.dart';
import 'add_item_sheet.dart';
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
    final taken = items.where((i) => i.status == 'assigned' && !i.isPersonal).toList();
    final own = items.where((i) => i.status == 'assigned' && i.isPersonal).toList();
    final all = [...taken, ...own];
    final sum = all.fold<double>(0, (s, i) => s + (parseMoney(i.price) ?? 0));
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
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 190),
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
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: _Stat(value: '${all.length}', label: 'позиций')),
                      const SizedBox(width: 8),
                      Expanded(child: _Stat(value: '≈ ${formatMoney(sum, compact: true)}', label: '${currencyLabel(circle.currency)} по ценам')),
                      const SizedBox(width: 8),
                      Expanded(child: _Stat(value: '$urgent', label: 'срочных', warn: urgent > 0)),
                    ],
                  ),
                  if (async.hasError && items.isEmpty)
                    ErrorView(error: async.error!, onRetry: () => ref.invalidate(myItemsProvider(circle.id)))
                  else if (async.isLoading && items.isEmpty)
                    const Padding(padding: EdgeInsets.only(top: 60), child: LoadingView())
                  else if (all.isEmpty)
                    const EmptyView(
                      icon: Icons.shopping_bag_outlined,
                      title: 'Здесь пусто',
                      subtitle: 'Отметьте позиции в общем списке и нажмите «Взять в работу» или добавьте что-то себе',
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
              bottom: 98,
              child: FilledButton.icon(
                onPressed: () => context.push('/checkout'),
                icon: const Icon(Icons.check_rounded),
                label: Text(all.isEmpty ? 'Купил без заявки — внести расход' : 'Я купил — оформить расход'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, this.warn = false});

  final String value;
  final String label;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return CardBox(
      color: warn ? c.warn : null,
      radius: 18,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: warn ? c.warnInk : c.text)),
          ),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: warn ? c.warnInk : c.muted, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
