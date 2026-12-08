import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_client.dart';
import 'providers.dart';

/// Items added without internet, waiting to be sent.
class PendingItems {
  const PendingItems({required this.id, required this.circleId, required this.items});

  final String id;
  final int circleId;
  final List<Map<String, dynamic>> items;

  Map<String, dynamic> toJson() => {'id': id, 'circle_id': circleId, 'items': items};

  factory PendingItems.fromJson(Map<String, dynamic> j) => PendingItems(
        id: j['id'] as String,
        circleId: j['circle_id'] as int,
        items: [for (final i in j['items'] as List) (i as Map).cast<String, dynamic>()],
      );
}

/// What the app keeps on the phone so it works without internet:
/// the last answers of GET requests and the queue of items added offline.
class OfflineStore implements OfflineCache {
  OfflineStore(this._prefs);

  final SharedPreferences _prefs;
  static const _cache = 'offline.cache.';
  static const _queue = 'offline.queue';

  @override
  Object? read(String key) {
    final raw = _prefs.getString('$_cache$key');
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, Object? data) async {
    try {
      await _prefs.setString('$_cache$key', jsonEncode(data));
    } catch (_) {
      // Not JSON (e.g. CSV) — just don't cache it.
    }
  }

  List<PendingItems> get pending {
    final raw = _prefs.getString(_queue);
    if (raw == null) return const [];
    try {
      return [for (final j in jsonDecode(raw) as List) PendingItems.fromJson((j as Map).cast<String, dynamic>())];
    } catch (_) {
      return const [];
    }
  }

  Future<void> savePending(List<PendingItems> list) =>
      list.isEmpty ? _prefs.remove(_queue) : _prefs.setString(_queue, jsonEncode([for (final p in list) p.toJson()]));

  /// On logout: nothing of this account stays on the phone.
  Future<void> clear() async {
    for (final key in _prefs.getKeys().where((k) => k.startsWith(_cache) || k == _queue).toList()) {
      await _prefs.remove(key);
    }
  }
}

final offlineStoreProvider = Provider((ref) => OfflineStore(ref.watch(sharedPrefsProvider)));

/// false while the server can't be reached (the app shows saved data).
final onlineProvider = StateProvider<bool>((ref) => true);

/// The queue of items added offline.
class PendingItemsNotifier extends Notifier<List<PendingItems>> {
  @override
  List<PendingItems> build() => ref.watch(offlineStoreProvider).pending;

  Future<void> add(int circleId, List<Map<String, dynamic>> items) async {
    final next = [...state, PendingItems(id: DateTime.now().microsecondsSinceEpoch.toString(), circleId: circleId, items: items)];
    await ref.read(offlineStoreProvider).savePending(next);
    state = next;
  }

  Future<void> remove(String id) async {
    final next = state.where((p) => p.id != id).toList();
    await ref.read(offlineStoreProvider).savePending(next);
    state = next;
  }

  void reload() => state = ref.read(offlineStoreProvider).pending;
}

final pendingItemsProvider = NotifierProvider<PendingItemsNotifier, List<PendingItems>>(PendingItemsNotifier.new);
