import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../auth/auth_controller.dart';

class CirclesRepository {
  CirclesRepository(this._api);

  final ApiClient _api;

  Future<List<Circle>> list() async =>
      [for (final j in await _api.get<List<dynamic>>('/circles')) Circle.fromJson(j as Json)];

  Future<Circle> create(String name, String currency) async =>
      Circle.fromJson(await _api.post<Json>('/circles', {'name': name, 'currency': currency}));

  Future<JoinRequest> join(String code) async =>
      JoinRequest.fromJson(await _api.post<Json>('/circles/join', {'code': code}));

  Future<List<JoinRequest>> myRequests() async =>
      [for (final j in await _api.get<List<dynamic>>('/circles/join-requests/mine')) JoinRequest.fromJson(j as Json)];

  Future<void> cancelRequest(int id) => _api.delete<Json>('/circles/join-requests/$id');

  Future<List<Member>> members(int circleId) async =>
      [for (final j in await _api.get<List<dynamic>>('/circles/$circleId/members')) Member.fromJson(j as Json)];

  Future<void> setAlias(int userId, String alias) => _api.put<Json>('/users/$userId/alias', {'alias': alias});

  Future<void> deleteAlias(int userId) => _api.delete<Json>('/users/$userId/alias');

  Future<void> setReports(int circleId, int userId, bool value) =>
      _api.patch<Json>('/circles/$circleId/members/$userId/permissions', {'can_view_reports': value});

  Future<void> setRole(int circleId, int userId, String role) =>
      _api.patch<Json>('/circles/$circleId/members/$userId/role', {'role': role});

  Future<void> block(int circleId, int userId, DateTime until, String? reason) => _api.post<Json>(
        '/circles/$circleId/members/$userId/block',
        {'until': until.toUtc().toIso8601String(), if (reason != null && reason.isNotEmpty) 'reason': reason},
      );

  Future<void> unblock(int circleId, int userId) => _api.delete<Json>('/circles/$circleId/members/$userId/block');

  Future<void> remove(int circleId, int userId) => _api.delete<Json>('/circles/$circleId/members/$userId');

  Future<void> leave(int circleId) => _api.post<Json>('/circles/$circleId/leave');

  Future<void> transferOwnership(int circleId, int userId) =>
      _api.post<Json>('/circles/$circleId/transfer-ownership', {'user_id': userId});

  Future<Invite> createInvite(int circleId, {int hours = 72, int? maxUses}) async => Invite.fromJson(
        await _api.post<Json>('/circles/$circleId/invites', {'expires_in_hours': hours, if (maxUses != null) 'max_uses': maxUses}),
      );

  Future<List<Invite>> invites(int circleId) async =>
      [for (final j in await _api.get<List<dynamic>>('/circles/$circleId/invites')) Invite.fromJson(j as Json)];

  Future<void> revokeInvite(int circleId, int inviteId) => _api.delete<Json>('/circles/$circleId/invites/$inviteId');

  Future<List<JoinRequest>> joinRequests(int circleId) async =>
      [for (final j in await _api.get<List<dynamic>>('/circles/$circleId/join-requests')) JoinRequest.fromJson(j as Json)];

  Future<void> decide(int circleId, int requestId, bool approve) =>
      _api.post<Json>('/circles/$circleId/join-requests/$requestId/${approve ? 'approve' : 'reject'}');
}

final circlesRepositoryProvider = Provider((ref) => CirclesRepository(ref.watch(apiClientProvider)));

/// My circles. Reloaded whenever the signed-in user changes.
final circlesProvider = FutureProvider<List<Circle>>((ref) async {
  final me = await ref.watch(authControllerProvider.future);
  if (me == null) return const [];
  return ref.watch(circlesRepositoryProvider).list();
});

/// The circle the user is looking at, remembered between launches.
class CurrentCircleId extends Notifier<int?> {
  static const _key = 'current_circle_id';

  @override
  int? build() => ref.watch(sharedPrefsProvider).getInt(_key);

  Future<void> select(int id) async {
    state = id;
    await ref.read(sharedPrefsProvider).setInt(_key, id);
  }
}

final currentCircleIdProvider = NotifierProvider<CurrentCircleId, int?>(CurrentCircleId.new);

final currentCircleProvider = Provider<AsyncValue<Circle?>>((ref) {
  final id = ref.watch(currentCircleIdProvider);
  return ref.watch(circlesProvider).whenData((circles) {
    if (circles.isEmpty) return null;
    return circles.firstWhere((c) => c.id == id, orElse: () => circles.first);
  });
});

/// The current circle once it is known; screens inside the shell use this.
/// While the session ends (logout), screens may rebuild once more before the
/// router leaves them; they keep the last circle instead of failing.
final circleProvider = Provider<Circle>((ref) {
  final circle = ref.watch(currentCircleProvider).valueOrNull ?? _lastCircle;
  if (circle == null) throw StateError('No current circle');
  return _lastCircle = circle;
});
Circle? _lastCircle;

final membersProvider = FutureProvider.autoDispose.family<List<Member>, int>(
  (ref, circleId) => ref.watch(circlesRepositoryProvider).members(circleId),
);

/// My newest still-valid invite in this circle (loaded from the server, so it
/// survives restarts and follows the selected circle).
final myInviteProvider = FutureProvider.autoDispose.family<Invite?, int>((ref, circleId) async {
  final me = await ref.watch(authControllerProvider.future);
  final invites = await ref.watch(circlesRepositoryProvider).invites(circleId);
  for (final i in invites) {
    if (i.createdById == me?.id) return i;
  }
  return null;
});

final joinRequestsProvider = FutureProvider.autoDispose.family<List<JoinRequest>, int>(
  (ref, circleId) => ref.watch(circlesRepositoryProvider).joinRequests(circleId),
);

final myJoinRequestsProvider = FutureProvider.autoDispose<List<JoinRequest>>(
  (ref) => ref.watch(circlesRepositoryProvider).myRequests(),
);
