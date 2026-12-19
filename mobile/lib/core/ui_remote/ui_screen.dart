import 'package:flutter/material.dart';

/// A screen built from blocks the server lists (admin panel → «Дизайн» → «Обзор»).
///
/// The server only decides which blocks show, in which order and with which
/// words; every block draws itself and loads its own data, as before. Parsing is
/// forgiving: an unknown block type, action or icon is skipped, so a newer server
/// can never break an older app.

/// Routes an action may open (the same whitelist as on the server).
const uiRoutes = {'/list', '/my', '/reports', '/circle', '/settings'};

/// Bottom sheets an action may open.
const uiSheets = {'income', 'quick_expense'};

/// Block types this app can draw. A type not listed here is skipped.
const uiBlockTypes = {
  'circle_header',
  'month_spending',
  'balance_card',
  'quick_buttons',
  'feed',
  'banner',
  'text',
  'spacer',
};

const _icons = <String, IconData>{
  'info': Icons.info_outline_rounded,
  'gift': Icons.card_giftcard_outlined,
  'star': Icons.star_outline_rounded,
  'chart': Icons.bar_chart_rounded,
  'wallet': Icons.account_balance_wallet_outlined,
  'savings': Icons.savings_outlined,
  'celebration': Icons.celebration_outlined,
  'warning': Icons.warning_amber_rounded,
  'income': Icons.south_west_rounded,
  'add': Icons.add_rounded,
  'list': Icons.format_list_bulleted_rounded,
  'settings': Icons.settings_outlined,
  'home': Icons.home_outlined,
  'group': Icons.group_outlined,
  'bag': Icons.shopping_bag_outlined,
  'more': Icons.more_horiz_rounded,
  'link': Icons.open_in_new_rounded,
};

IconData? uiIcon(String? name) => _icons[name];

/// Opens a whitelisted route or bottom sheet. Anything else can't be built.
sealed class UiAction {
  const UiAction();

  static UiAction? fromJson(Object? json) {
    if (json is! Map) return null;
    switch (json['type']) {
      case 'navigate':
        final route = json['route'];
        return route is String && uiRoutes.contains(route) ? UiNavigate(route) : null;
      case 'sheet':
        final name = json['name'];
        return name is String && uiSheets.contains(name) ? UiSheet(name) : null;
      case 'open_url':
        final uri = Uri.tryParse(json['url'] is String ? json['url'] as String : '');
        return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty ? UiOpenUrl(uri) : null;
    }
    return null;
  }
}

class UiNavigate extends UiAction {
  const UiNavigate(this.route);
  final String route;
}

class UiSheet extends UiAction {
  const UiSheet(this.name);
  final String name;
}

/// An https page; the app also checks its domain against the bundle's `link_domains`.
class UiOpenUrl extends UiAction {
  const UiOpenUrl(this.uri);
  final Uri uri;
}

/// Who a block is for, so the app knows whether to show it.
class UiViewer {
  const UiViewer({this.role, this.circleKind, this.signedUpAt});

  /// owner / admin / member in the current circle.
  final String? role;

  /// personal («Моё») or family.
  final String? circleKind;
  final DateTime? signedUpAt;
}

DateTime? _date(Object? v) {
  if (v is! String) return null;
  final d = DateTime.tryParse(v);
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

class UiBlock {
  const UiBlock({
    required this.id,
    required this.type,
    this.props = const {},
    this.action,
    this.from,
    this.to,
    this.roles,
    this.circleKinds,
    this.newUsersDays,
  });

  final String id;
  final String type;
  final Map<String, Object?> props;
  final UiAction? action;

  /// Shown only between these days (the phone's own date), both included.
  final DateTime? from, to;

  /// Shown only to these roles / in these kinds of circle / to people who signed up lately.
  final Set<String>? roles, circleKinds;
  final int? newUsersDays;

  static UiBlock? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final type = json['type'];
    if (id is! String || type is! String || !uiBlockTypes.contains(type)) return null;
    final props = json['props'];
    final show = json['show'];
    return UiBlock(
      id: id,
      type: type,
      props: props is Map ? props.cast<String, Object?>() : const {},
      action: UiAction.fromJson(json['action']),
      from: show is Map ? _date(show['from']) : null,
      to: show is Map ? _date(show['to']) : null,
      roles: show is Map ? _strings(show['roles']) : null,
      circleKinds: show is Map ? _strings(show['circle_kinds']) : null,
      newUsersDays: show is Map && show['new_users_days'] is int ? show['new_users_days'] as int : null,
    );
  }

  static Set<String>? _strings(Object? v) => v is List ? v.whereType<String>().toSet() : null;

  bool visibleOn(DateTime now) {
    final day = DateTime(now.year, now.month, now.day);
    if (from != null && day.isBefore(from!)) return false;
    if (to != null && day.isAfter(to!)) return false;
    return true;
  }

  /// Within its dates and meant for this person. When the app can't tell (no role yet,
  /// unknown sign-up date), a block with that condition stays hidden.
  bool visibleFor(UiViewer viewer, DateTime now) {
    if (!visibleOn(now)) return false;
    if (roles != null && !roles!.contains(viewer.role)) return false;
    if (circleKinds != null && !circleKinds!.contains(viewer.circleKind)) return false;
    final days = newUsersDays;
    if (days != null) {
      final since = viewer.signedUpAt;
      if (since == null || now.difference(since).inDays >= days) return false;
    }
    return true;
  }

  String? text(String key) {
    final v = props[key];
    return v is String && v.trim().isNotEmpty ? v : null;
  }

  bool flag(String key, {required bool fallback}) {
    final v = props[key];
    return v is bool ? v : fallback;
  }

  int number(String key, {required int fallback, int min = 0, int max = 1000}) {
    final v = props[key];
    return v is num ? v.round().clamp(min, max) : fallback;
  }
}

class UiFab {
  const UiFab({required this.label, required this.action, this.icon, this.primary = true});

  final String label;
  final String? icon;
  final bool primary;
  final UiAction action;

  static UiFab? fromJson(Object? json) {
    if (json is! Map) return null;
    final label = json['label'];
    final action = UiAction.fromJson(json['action']);
    if (label is! String || label.trim().isEmpty || action == null) return null;
    final icon = json['icon'];
    return UiFab(label: label, action: action, icon: icon is String ? icon : null, primary: json['style'] != 'secondary');
  }
}

class UiScreen {
  const UiScreen({required this.blocks, this.fab = const []});

  final List<UiBlock> blocks;
  final List<UiFab> fab;

  static UiScreen? fromJson(Object? json) {
    if (json is! Map) return null;
    final blocks = json['blocks'];
    if (blocks is! List) return null;
    final fab = json['fab'];
    return UiScreen(
      blocks: blocks.map(UiBlock.fromJson).nonNulls.toList(),
      fab: fab is List ? fab.take(3).map(UiFab.fromJson).nonNulls.toList() : const [],
    );
  }

  /// «Обзор» in «Моё» as the app draws it without the server.
  static const personalHome = UiScreen(
    blocks: [
      UiBlock(id: 'header', type: 'circle_header'),
      UiBlock(id: 'month', type: 'month_spending'),
      UiBlock(id: 'balance', type: 'balance_card'),
      UiBlock(id: 'quick', type: 'quick_buttons'),
      UiBlock(id: 'feed', type: 'feed'),
    ],
    fab: [
      UiFab(label: 'Приход', icon: 'income', primary: false, action: UiSheet('income')),
      UiFab(label: 'Расход', icon: 'add', action: UiSheet('quick_expense')),
    ],
  );
}

/// One tab of the bottom menu as the server sets it.
class UiNavTab {
  const UiNavTab({required this.tab, required this.label, this.icon});

  /// list / my / reports / circle.
  final String tab;
  final String label;
  final String? icon;

  static const tabs = {'list', 'my', 'reports', 'circle'};

  static UiNavTab? fromJson(Object? json) {
    if (json is! Map) return null;
    final tab = json['tab'];
    final label = json['label'];
    if (tab is! String || !tabs.contains(tab) || label is! String || label.trim().isEmpty) return null;
    final icon = json['icon'];
    return UiNavTab(tab: tab, label: label, icon: icon is String ? icon : null);
  }

  /// The menu for one kind of circle, or null to keep the built-in one.
  static List<UiNavTab>? listFromJson(Object? json, {required bool personal}) {
    if (json is! List) return null;
    final seen = <String>{};
    final result = [
      for (final t in json.map(UiNavTab.fromJson).nonNulls)
        if (!(personal && t.tab == 'my') && seen.add(t.tab)) t,
    ];
    // The home tab must stay, and one tab is no menu.
    return result.length >= 2 && seen.contains('list') ? result : null;
  }
}
