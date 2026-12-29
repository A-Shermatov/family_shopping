import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/offline.dart';
import '../../core/providers.dart';
import '../../core/push/shade.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui_remote/ui_blocks.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/ui_remote/ui_bundle.dart';
import '../auth/auth_controller.dart';
import '../circles/circle_switcher.dart';
import '../circles/circles_data.dart';
import '../personal/quick_expense_sheet.dart';
import 'add_item_sheet.dart';
import '../../core/paging/paged.dart';
import 'day_groups.dart';
import 'item_details_sheet.dart';
import 'item_tile.dart';
import 'items_data.dart';

enum _Filter { all, goods, services, urgent }

/// «Общий список»: what the circle needs; select items and take them into work.
class SharedListScreen extends ConsumerStatefulWidget {
  const SharedListScreen({super.key});

  @override
  ConsumerState<SharedListScreen> createState() => _SharedListScreenState();
}

class _SharedListScreenState extends ConsumerState<SharedListScreen> with WidgetsBindingObserver {
  final Set<int> _selected = {};
  _Filter _filter = _Filter.all;

  /// Days folded by a tap on their heading (kept while the app is open).
  static final Set<DateTime> _collapsed = {};

  // «Новые для вас». The server says which items are new; once the list has been on
  // screen for [_seenAfter], it is marked as seen (the counters drop to 0 and the
  // circle's notifications leave the shade on all my phones). The blue dots stay
  // until I leave the list, so I can still see what was new.
  static const _seenAfter = Duration(seconds: 2);
  final Set<int> _fresh = {};
  final Set<int> _marked = {};
  int? _visitCircle;
  bool _visitMarked = false;
  bool _visible = false;
  bool _resumed = true;
  Timer? _seenTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resumed = WidgetsBinding.instance.lifecycleState == null || WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _seenTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed != _resumed) setState(() => _resumed = resumed);
  }

  void _endVisit() {
    _seenTimer?.cancel();
    _fresh.clear();
    _marked.clear();
    _visitMarked = false;
  }

  /// Called from build: keeps track of what is new in this visit and marks the list as
  /// seen after it has been on screen (this tab, no other screen on top, app in front).
  void _trackNew(Circle circle, List<Item> items, {required bool loaded}) {
    final visible = _resumed && TickerMode.of(context) && (ModalRoute.of(context)?.isCurrent ?? true);
    if (_visitCircle != circle.id) {
      _endVisit();
      _visitCircle = circle.id;
    }
    if (!visible) {
      if (_visible) _endVisit();
      _visible = false;
      return;
    }
    _visible = true;
    final newIds = [for (final i in items) if (i.isNew) i.id];
    _fresh.addAll(newIds);
    final unmarked = newIds.any((id) => !_marked.contains(id));
    if (!loaded || (_visitMarked && !unmarked) || (_seenTimer?.isActive ?? false)) return;
    _seenTimer = Timer(_seenAfter, () => _markSeen(circle.id, newIds));
  }

  Future<void> _markSeen(int circleId, List<int> ids) async {
    if (!mounted || !_visible || _visitCircle != circleId) return;
    _visitMarked = true;
    _marked.addAll(ids);
    unawaited(clearCircleNotifications(circleId)); // this phone at once; the others get a silent push
    try {
      await ref.read(itemsRepositoryProvider).markSeen(circleId);
    } catch (_) {
      return; // offline: tried again on the next visit
    }
    if (!mounted || ids.isEmpty) return;
    // Reload so the counters (tab, circle switcher) drop to 0; the dots stay for this visit.
    ref.invalidate(sharedItemsProvider(circleId));
    ref.invalidate(sharedSummaryProvider(circleId));
    ref.invalidate(circlesProvider);
  }

  /// Group the list by «где купить» so each shop is one stop.
  bool _byPlace = false;

  bool _matches(Item i) => switch (_filter) {
        _Filter.all => true,
        _Filter.goods => !i.isService,
        _Filter.services => i.isService,
        _Filter.urgent => i.isUrgent,
      };

  Future<void> _claim(Circle circle) async {
    final ids = _selected.toList();
    final result = await ref.read(itemsRepositoryProvider).claim(circle.id, ids);
    setState(_selected.clear);
    invalidateItems(ref, circle.id);
    if (result.unavailable.isEmpty) {
      showMessage('Взято в работу: ${result.claimed.length}. Они в «Моём списке»');
    } else {
      final takers = {for (final p in result.unavailable.map((u) => u.$2).whereType<Person>()) p.id: p}.values.toList();
      final who = takers.map((p) => p.displayName).join(', ');
      final taken = takers.isEmpty
          ? 'недоступны'
          : takers.length == 1
              ? '${takers.first.past('взял')} $who'
              : 'взяли $who';
      showMessage('Взято: ${result.claimed.length}. Ещё ${result.unavailable.length} уже $taken');
    }
  }

  Future<void> _itemActions(Circle circle, Item item) async {
    if (!item.canEdit) return;
    final action = await showMenuSheet<String>(
      context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Изменить'), onTap: () => Navigator.pop(ctx, 'edit')),
            ListTile(
              leading: Icon(Icons.delete_outline, color: context.colors.danger),
              title: Text('Удалить', style: TextStyle(color: context.colors.danger)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'edit') {
      await showItemSheet(context, circle, item: item);
    } else if (action == 'delete') {
      if (!await confirm(context, title: 'Удалить «${item.title}»?', ok: 'Удалить', danger: true)) return;
      try {
        await ref.read(itemsRepositoryProvider).cancel(circle.id, item.id);
        invalidateItems(ref, circle.id);
      } catch (e) {
        showError(e);
      }
    }
  }

  Future<void> _addMenu(Circle circle) async {
    final c = context.colors;
    final choice = await showMenuSheet<String>(
      context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _MenuRow(icon: Icons.format_list_bulleted_rounded, bg: c.accSoft, fg: c.accInk, title: 'Заявка в общий список', sub: 'Купит тот, кто пойдёт в магазин', onTap: () => Navigator.pop(ctx, 'common')),
              _MenuRow(icon: Icons.favorite_border_rounded, bg: c.carry, fg: c.carryInk, title: 'Себе в список', sub: 'Свои хотелки — купите сами', onTap: () => Navigator.pop(ctx, 'personal')),
              _MenuRow(icon: Icons.storefront_outlined, bg: c.warn, fg: c.warnInk, title: 'Покупка без заявки', sub: 'Зашли в магазин и что-то купили', onTap: () => Navigator.pop(ctx, 'unplanned')),
              _MenuRow(icon: Icons.payments_outlined, bg: c.sunk, fg: c.text, title: 'Просто расход', sub: 'Сумма и категория — себе в «Моё» или в семью', onTap: () => Navigator.pop(ctx, 'expense')),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'unplanned') {
      context.push('/checkout');
    } else if (choice == 'expense') {
      await showQuickExpense(context, circle: circle);
    } else {
      await showItemSheet(context, circle, personal: choice == 'personal');
    }
  }


  Widget _selectionBar(AppColors c, Circle circle) {
    return SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
                  decoration: BoxDecoration(color: c.acc, borderRadius: BorderRadius.circular(context.shape.cardLike(22))),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Выбрано: ${_selected.length}', style: TextStyle(color: c.accFg, fontWeight: FontWeight.w800, fontSize: 15)),
                            GestureDetector(
                              onTap: () => setState(_selected.clear),
                              child: Text('Сбросить', style: TextStyle(color: c.accFg.withValues(alpha: .8), fontSize: 12.5)),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: c.card,
                            foregroundColor: c.accInk,
                            minimumSize: const Size(0, 48),
                          ),
                          onPressed: () => _claim(circle).catchError(showError),
                          child: const Text('Взять в работу'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
  }

  Widget _openTile(Circle circle, Item item) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ItemTile(
          item: item,
          currency: circle.currency,
          isNew: _fresh.contains(item.id),
          showTime: true,
          selected: _selected.contains(item.id),
          onSelect: () => setState(() => _selected.contains(item.id) ? _selected.remove(item.id) : _selected.add(item.id)),
          onTap: () => showItemDetails(context, circle, item),
          onLongPress: () => _itemActions(circle, item),
        ),
      );

  /// Shops in alphabetical order, «Где угодно» last; inside a shop the newest added on top.
  List<(String, List<Item>)> _groupByPlace(List<Item> items) {
    const anywhere = 'Где угодно';
    final groups = <String, List<Item>>{};
    final names = <String, String>{};
    for (final i in items) {
      final place = i.preferredPlace?.trim();
      final key = place == null || place.isEmpty ? '' : place.toLowerCase();
      names.putIfAbsent(key, () => key.isEmpty ? anywhere : place!);
      groups.putIfAbsent(key, () => []).add(i);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => a.isEmpty ? 1 : (b.isEmpty ? -1 : a.compareTo(b)));
    return [for (final k in keys) (names[k]!, groups[k]!..sort(byNewest))];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final circle = ref.watch(circleProvider);
    final pending = [
      for (final p in ref.watch(pendingItemsProvider))
        if (p.circleId == circle.id) ...p.items,
    ];
    final me = ref.watch(authControllerProvider).valueOrNull;
    final itemsAsync = ref.watch(sharedItemsProvider(circle.id));
    final items = itemsAsync.valueOrNull?.items ?? const <Item>[];
    final hasMore = itemsAsync.valueOrNull?.hasMore ?? false;
    // Totals of the whole list; what is loaded stands in until they arrive.
    final summary = ref.watch(sharedSummaryProvider(circle.id)).valueOrNull;
    final open = newestFirst(items.where((i) => i.status == 'open'));
    _trackNew(circle, open, loaded: itemsAsync.hasValue && !itemsAsync.isLoading);
    final todayAdded = summary?.addedToday ?? addedToday(items.where((i) => !i.isPersonal));
    final freshCount = open.where((i) => _fresh.contains(i.id)).length;
    final taken = newestFirst(items.where((i) => i.status == 'assigned' && !i.isPersonal));
    final shown = open.where(_matches).toList();
    // Urgent ones sit in their own block on top, whatever the date, shop or filter.
    final urgentShown = shown.where((i) => i.isUrgent).toList();
    final restShown = shown.where((i) => !i.isUrgent).toList();
    final sum = parseMoney(summary?.openSum) ?? open.fold<double>(0, (s, i) => s + (parseMoney(i.price) ?? 0));
    final urgent = summary?.urgent ?? open.where((i) => i.isUrgent).length;
    _selected.removeWhere((id) => !open.any((i) => i.id == id));
    final allSelected = shown.isNotEmpty && shown.every((i) => _selected.contains(i.id));

    return Scaffold(
      floatingActionButton: _selected.isEmpty
          ? Padding(
              padding: EdgeInsets.only(bottom: fabLift(context)),
              child: FloatingActionButton(
                tooltip: 'Добавить',
                backgroundColor: c.acc,
                foregroundColor: c.accFg,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.shape.cardLike(20))),
                onPressed: () => _addMenu(circle),
                child: const Icon(Icons.add_rounded, size: 28),
              ),
            )
          : null,
      body: Stack(
        children: [
          SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () {
            ref.invalidate(sharedSummaryProvider(circle.id));
            return ref.refresh(sharedItemsProvider(circle.id).future);
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottomClearance(context) + 90),
            children: [
              Row(
                children: [
                  _RoundButton(
                    tooltip: 'Профиль и настройки',
                    onTap: () => context.push('/settings'),
                    color: c.accSoft,
                    child: Text(me == null ? '?' : String.fromCharCode(me.name.runes.first).toUpperCase(),
                        style: TextStyle(color: c.accInk, fontWeight: FontWeight.w800, fontSize: 16)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Material(
                      color: c.card,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => showCircleSwitcher(context),
                        child: SizedBox(
                          height: 44,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(child: Text(circle.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                              const Icon(Icons.expand_more_rounded, size: 20),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _RoundButton(
                    tooltip: 'Пригласить',
                    onTap: () => context.go('/circle'),
                    color: c.card,
                    child: Icon(Icons.person_add_alt_rounded, color: c.text, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const UiSlot('shared_list_top', bottom: 14), // banners from the admin panel, if any
              _Hero(
                count: summary?.open ?? open.length,
                sum: sum,
                urgent: urgent,
                currency: circle.currency,
                taken: taken,
                addedToday: todayAdded,
                fresh: freshCount,
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final (f, label) in [(_Filter.all, 'Все'), (_Filter.goods, 'Товары'), (_Filter.services, 'Услуги'), (_Filter.urgent, 'Срочные')])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoicePill(label: label, selected: _filter == f, onTap: () => setState(() => _filter = f)),
                      ),
                    ChoicePill(label: 'По магазинам', selected: _byPlace, onTap: () => setState(() => _byPlace = !_byPlace)),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              if (itemsAsync.hasError && items.isEmpty)
                ErrorView(error: itemsAsync.error!, onRetry: () => ref.invalidate(sharedItemsProvider(circle.id)))
              else if (itemsAsync.isLoading && items.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 60), child: LoadingView())
              else ...[
                SectionLabel(
                  'Нужно купить',
                  trailing: shown.isEmpty
                      ? null
                      : TextButton(
                          onPressed: () => setState(() {
                            if (allSelected) {
                              _selected.removeAll(shown.map((i) => i.id));
                            } else {
                              _selected.addAll(shown.map((i) => i.id));
                            }
                          }),
                          child: Text(allSelected ? 'Снять выбор' : 'Взять все'),
                        ),
                ),
                if (pending.isNotEmpty) ...[
                  for (final p in pending)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: CardBox(
                        color: c.sunk,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: Row(
                          children: [
                            Icon(Icons.cloud_upload_outlined, color: c.muted, size: 20),
                            const SizedBox(width: 10),
                            Expanded(child: Text(p['title'] as String, style: const TextStyle(fontWeight: FontWeight.w700))),
                            Text('ждёт связи', style: TextStyle(color: c.muted, fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                ],
                if (shown.isEmpty && pending.isEmpty && !hasMore)
                  EmptyView(
                      icon: Icons.check_circle_outline_rounded,
                      title: uiText(ref, 'shared_list.empty_title', 'Всё куплено'),
                      subtitle: uiText(ref, 'shared_list.empty_text', 'Нажмите «+», чтобы добавить заявку'),
                    )
                else ...[
                if (urgentShown.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
                    child: Row(
                      children: [
                        Icon(Icons.priority_high_rounded, size: 18, color: c.warnInk),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text('Срочно', style: TextStyle(fontWeight: FontWeight.w800, color: c.warnInk)),
                        ),
                        Text('${urgentShown.length}', style: TextStyle(color: c.warnInk, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                  for (final item in urgentShown) _openTile(circle, item),
                  if (restShown.isNotEmpty) const SizedBox(height: 6),
                ],
                if (_byPlace)
                  for (final group in _groupByPlace(restShown)) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
                      child: Row(
                        children: [
                          Icon(Icons.storefront_outlined, size: 16, color: c.muted),
                          const SizedBox(width: 6),
                          Expanded(child: Text(group.$1, style: const TextStyle(fontWeight: FontWeight.w800))),
                          Text('${group.$2.length}', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                    for (final item in group.$2) _openTile(circle, item),
                  ]
                else
                  // By the day they were added: a heading only for days with additions.
                  for (final group in groupByDay(restShown)) ...[
                    _DayHeader(
                      title: dayTitle(group.day),
                      count: group.items.length,
                      fresh: group.items.where((i) => _fresh.contains(i.id)).length,
                      collapsed: _collapsed.contains(group.day),
                      onTap: () => setState(
                        () => _collapsed.contains(group.day) ? _collapsed.remove(group.day) : _collapsed.add(group.day),
                      ),
                    ),
                    if (!_collapsed.contains(group.day))
                      for (final item in group.items) _openTile(circle, item),
                  ],
                ],
                // Older requests load as the list is scrolled to its end.
                LoadMoreFooter(
                  hasMore: hasMore,
                  loading: itemsAsync.isLoading,
                  error: itemsAsync.hasError && items.isNotEmpty ? itemsAsync.error : null,
                  onLoadMore: () => loadMoreShared(ref, circle.id),
                ),
                if (taken.isNotEmpty) ...[
                  const SectionLabel('Уже взяли'),
                  for (final item in taken)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ItemTile(
                        item: item,
                        currency: circle.currency,
                        dimmed: true,
                        onTap: () => showItemDetails(context, circle, item),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Avatar(letter: item.assignee?.initial ?? '?', size: 26, seed: item.assignee?.id ?? 0),
                            const SizedBox(width: 6),
                            Text(item.assignee?.displayName ?? '', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
          if (_selected.isNotEmpty) Positioned(left: 0, right: 0, bottom: 0, child: _selectionBar(c, circle)),
        ],
      ),
    );
  }
}

class _Hero extends ConsumerWidget {
  const _Hero({
    required this.count,
    required this.sum,
    required this.urgent,
    required this.currency,
    required this.taken,
    required this.addedToday,
    required this.fresh,
  });

  final int count;
  final double sum;
  final int urgent;
  final String currency;
  final List<Item> taken;

  /// Added to the list today (by anyone) and «новых для вас» in this visit.
  final int addedToday;
  final int fresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final takers = {for (final i in taken) if (i.assignee != null) i.assignee!.id: i.assignee!}.values.toList();
    final title = sum > 0 ? '$count поз. · ≈ ${formatMoney(sum, compact: true)} ${currencyLabel(currency)}' : '$count поз.';
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: c.heroBox(context.shape.cardLike(24)),
      child: Stack(
        children: [
          Positioned(
            right: -30,
            top: -40,
            child: Container(width: 150, height: 150, decoration: BoxDecoration(color: c.heroChip, shape: BoxShape.circle)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(uiText(ref, 'shared_list.title', 'Общий список'), style: TextStyle(color: c.heroMuted, fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 2),
                Text(title, style: TextStyle(color: c.heroFg, fontWeight: FontWeight.w800, fontSize: 25, letterSpacing: -.4)),
                if (addedToday > 0 || fresh > 0) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (addedToday > 0)
                        Text('Сегодня добавили $addedToday', style: TextStyle(color: c.heroFg, fontWeight: FontWeight.w700, fontSize: 13.5)),
                      if (fresh > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: c.heroChip, borderRadius: BorderRadius.circular(99)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(width: 8, height: 8, decoration: const BoxDecoration(color: newItemDot, shape: BoxShape.circle)),
                              const SizedBox(width: 6),
                              Text('$fresh ${plural(fresh, 'новая', 'новые', 'новых')} для вас',
                                  style: TextStyle(color: c.heroFg, fontWeight: FontWeight.w800, fontSize: 12.5)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        takers.isEmpty ? 'Никто пока не в магазине' : 'В работе у: ${takers.map((p) => p.displayName).join(', ')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.heroMuted, fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                    ),
                    if (urgent > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(color: c.heroChip, borderRadius: BorderRadius.circular(99)),
                        child: Text('$urgent срочно', style: TextStyle(color: c.heroFg, fontWeight: FontWeight.w800, fontSize: 12)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// «Сегодня  4 · 3 новых ⌄» — a tap folds or unfolds that day.
class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.title,
    required this.count,
    required this.fresh,
    required this.collapsed,
    required this.onTap,
  });

  final String title;
  final int count;
  final int fresh;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      expanded: !collapsed,
      label: collapsed ? '$title, свернуто, $count' : '$title, $count',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 0, 10),
          child: Row(
            children: [
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800))),
              Text(
                fresh > 0 ? '$count · $fresh ${plural(fresh, 'новая', 'новые', 'новых')}' : '$count',
                style: TextStyle(color: fresh > 0 ? newItemDot : c.muted, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 4),
              AnimatedRotation(
                turns: collapsed ? -0.25 : 0,
                duration: const Duration(milliseconds: 180),
                child: Icon(Icons.expand_more_rounded, size: 22, color: c.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.child, required this.onTap, required this.tooltip, required this.color});

  final Widget child;
  final VoidCallback onTap;
  final String tooltip;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 44, height: 44, child: Center(child: child)),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.bg, required this.fg, required this.title, required this.sub, required this.onTap});

  final IconData icon;
  final Color bg;
  final Color fg;
  final String title;
  final String sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
        child: Icon(icon, color: fg),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(sub, style: TextStyle(color: context.colors.muted, fontSize: 12.5)),
    );
  }
}
