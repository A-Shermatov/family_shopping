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

/// My items from one circle: taken from its shared list, and my own wishes there.
class MyCircleItems {
  const MyCircleItems(this.circle, this.taken, this.own);

  final Circle circle;
  final List<Item> taken;
  final List<Item> own;

  List<Item> get all => [...taken, ...own];
}

/// «Мой список» across all my (non-personal) circles: the current circle first,
/// then the rest by name; only circles where I have something.
class MyItemsEverywhere {
  const MyItemsEverywhere(this.groups, {this.loading = false, this.error});

  final List<MyCircleItems> groups;
  final bool loading;
  final Object? error;

  int get count => groups.fold(0, (n, g) => n + g.all.length);
}

final myItemsEverywhereProvider = Provider.autoDispose<MyItemsEverywhere>((ref) {
  final circles = [
    for (final c in ref.watch(circlesProvider).valueOrNull ?? const <Circle>[])
      if (!c.isPersonal) c,
  ];
  final currentId = ref.watch(currentCircleIdProvider);
  final groups = <MyCircleItems>[];
  var loading = false;
  Object? error;
  for (final c in circles) {
    final async = ref.watch(myItemsProvider(c.id));
    if (async.isLoading && !async.hasValue) loading = true;
    if (async.hasError && !async.hasValue) error ??= async.error;
    final items = async.valueOrNull ?? const <Item>[];
    final taken = newestFirst(items.where((i) => i.status == 'assigned' && !i.isPersonal));
    final own = newestFirst(items.where((i) => i.status == 'assigned' && i.isPersonal));
    if (taken.isNotEmpty || own.isNotEmpty) groups.add(MyCircleItems(c, taken, own));
  }
  groups.sort((a, b) {
    if (a.circle.id == currentId) return -1;
    if (b.circle.id == currentId) return 1;
    return a.circle.name.toLowerCase().compareTo(b.circle.name.toLowerCase());
  });
  return MyItemsEverywhere(groups, loading: loading, error: error);
});

/// «Мой список»: what I took from the shared lists of all my circles plus my own wishes,
/// grouped by circle; one checkout covers them all.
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

  Future<void> _refresh(WidgetRef ref) async {
    final circles = ref.read(circlesProvider).valueOrNull ?? const <Circle>[];
    await Future.wait([
      for (final c in circles)
        if (!c.isPersonal) ref.refresh(myItemsProvider(c.id).future).catchError((_) => const <Item>[]),
    ]);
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final circle = ref.watch(circleProvider);
    final mine = ref.watch(myItemsEverywhereProvider);
    final families = ref.watch(familyCirclesProvider).valueOrNull ?? [circle];
    final groups = mine.groups;
    final all = [for (final g in groups) ...g.all];
    final several = groups.length > 1;
    // The sum only makes sense in one currency: shown when everything is in one circle.
    final sum = several ? 0.0 : all.fold<double>(0, (s, i) => s + (parseMoney(i.price) ?? 0));
    final sumCurrency = groups.isEmpty ? circle.currency : groups.first.circle.currency;
    final myGender = ref.watch(authControllerProvider).valueOrNull?.gender;
    final bought = pastVerb('купил', myGender);
    final boughtCap = pastVerb('Купил', myGender);
    final urgent = all.where((i) => i.isUrgent).length;

    Widget releaseButton(Circle circle, Item item) => IconButton.filledTonal(
          tooltip: item.isPersonal ? 'Перенести в общий список' : 'Вернуть в общий список',
          style: IconButton.styleFrom(backgroundColor: c.sunk, foregroundColor: c.text),
          onPressed: () => _release(ref, circle, item),
          icon: Icon(item.isPersonal ? Icons.group_add_outlined : Icons.undo_rounded, size: 19),
        );

    Widget tile(Circle circle, Item item) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ItemTile(
            item: item,
            currency: circle.currency,
            onTap: () => showItemDetails(context, circle, item),
            onLongPress: item.isPersonal ? () => showItemSheet(context, circle, item: item) : null,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (item.price != null)
                Text('${formatMoney(item.price, compact: true)} ', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
              releaseButton(circle, item),
            ]),
          ),
        );

    List<Widget> section(MyCircleItems g) => [
          if (several)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 2),
              child: Row(
                children: [
                  Icon(Icons.groups_2_outlined, size: 18, color: c.accInk),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(g.circle.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                  Text('${g.all.length}', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          if (g.taken.isNotEmpty) ...[
            const SectionLabel('Из общего списка'),
            for (final item in g.taken) tile(g.circle, item),
          ],
          if (g.own.isNotEmpty) ...[
            const SectionLabel('Мои хотелки'),
            for (final item in g.own) tile(g.circle, item),
          ],
        ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            RefreshIndicator(
              onRefresh: () => _refresh(ref),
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
                  if (mine.error != null && all.isEmpty)
                    ErrorView(error: mine.error!, onRetry: () => ref.invalidate(myItemsProvider))
                  else if (mine.loading && all.isEmpty)
                    const Padding(padding: EdgeInsets.only(top: 60), child: LoadingView())
                  else if (all.isEmpty)
                    EmptyView(
                      icon: Icons.shopping_bag_outlined,
                      title: uiText(ref, 'my_list.empty_title', 'Здесь пусто'),
                      subtitle: uiText(ref, 'my_list.empty_text',
                          'Отметьте позиции в общем списке и нажмите «Взять в работу» или добавьте что-то себе'),
                    )
                  else
                    for (final g in groups) ...section(g),
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: bottomClearance(context) + 12,
              child: FilledButton.icon(
                // One checkout covers all circles: a total and a category per circle there.
                onPressed: () => context.push('/checkout'),
                icon: const Icon(Icons.check_rounded),
                label: Text(
                  all.isEmpty
                      ? '$boughtCap без заявки — внести расход'
                      : sum > 0
                          ? 'Я $bought — оформить · ≈ ${formatMoney(sum, compact: true)} ${currencyLabel(sumCurrency)}'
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
