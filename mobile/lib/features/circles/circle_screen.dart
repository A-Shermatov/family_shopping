import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../auth/auth_controller.dart';
import '../family/balances_screen.dart';
import '../family/circle_settings_sheet.dart';
import '../family/recurring_screen.dart';
import '../items/items_data.dart';
import 'circles_data.dart';
import '../lock/app_lock.dart';

/// «Круг»: invite, members with personal aliases, roles, report access, blocking.
class CircleScreen extends ConsumerStatefulWidget {
  const CircleScreen({super.key});

  @override
  ConsumerState<CircleScreen> createState() => _CircleScreenState();
}

class _CircleScreenState extends ConsumerState<CircleScreen> {
  bool _inviteBusy = false;

  CirclesRepository get _repo => ref.read(circlesRepositoryProvider);

  /// Creates a fresh code; the previous one (if any) stops working.
  Future<void> _newInvite(Circle circle, Invite? old) async {
    if (_inviteBusy) return;
    setState(() => _inviteBusy = true);
    try {
      if (old != null) await _repo.revokeInvite(circle.id, old.id);
      await _repo.createInvite(circle.id);
      ref.invalidate(myInviteProvider(circle.id));
      if (old != null) showMessage('Новый код создан, старый больше не действует');
    } catch (e) {
      showError(e);
    } finally {
      if (mounted) setState(() => _inviteBusy = false);
    }
  }

  void _refresh(Circle circle) {
    ref.invalidate(membersProvider(circle.id));
    ref.invalidate(circlesProvider);
  }

  Future<void> _run(Circle circle, Future<void> Function() action, [String? done]) async {
    try {
      await action();
      _refresh(circle);
      if (done != null) showMessage(done);
    } catch (e) {
      showError(e);
    }
  }

  Future<void> _memberActions(Circle circle, Member m) async {
    final c = context.colors;
    final action = await showMenuSheet<String>(
      context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(m.user.displayName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              subtitle: Text('В профиле: ${m.user.name}'),
            ),
            ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Изменить подпись'), onTap: () => Navigator.pop(ctx, 'alias')),
            if (circle.isOwner) ...[
              ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: Text(m.role == 'admin' ? 'Сделать участником' : 'Сделать администратором'),
                subtitle: const Text('Администратор принимает заявки на вступление'),
                onTap: () => Navigator.pop(ctx, 'role'),
              ),
              ListTile(leading: const Icon(Icons.workspace_premium_outlined), title: const Text('Передать права владельца'), onTap: () => Navigator.pop(ctx, 'owner')),
              if (m.isBlocked)
                ListTile(leading: const Icon(Icons.lock_open_rounded), title: const Text('Снять блокировку'), onTap: () => Navigator.pop(ctx, 'unblock'))
              else
                ListTile(leading: const Icon(Icons.block_rounded), title: const Text('Заблокировать до даты'), onTap: () => Navigator.pop(ctx, 'block')),
              ListTile(
                leading: Icon(Icons.person_remove_outlined, color: c.danger),
                title: Text('Исключить из круга', style: TextStyle(color: c.danger)),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
            ],
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    final uid = m.user.id;
    switch (action) {
      case 'alias':
        await showAliasSheet(context, ref, m.user);
      case 'role':
        await _run(circle, () => _repo.setRole(circle.id, uid, m.role == 'admin' ? 'member' : 'admin'));
      case 'owner':
        if (await confirm(context, title: 'Передать права владельца?', text: '${m.user.displayName} станет владельцем, вы — администратором.')) {
          await _run(circle, () => _repo.transferOwnership(circle.id, uid), 'Права переданы');
        }
      case 'unblock':
        await _run(circle, () => _repo.unblock(circle.id, uid), 'Блокировка снята');
      case 'block':
        await _block(circle, m);
      case 'remove':
        if (await confirm(context, title: 'Исключить ${m.user.displayName}?', text: 'Позиции, которые ${m.user.past('взял')} ${m.user.displayName}, вернутся в общий список.', ok: 'Исключить', danger: true)) {
          await _run(circle, () => _repo.remove(circle.id, uid), 'Участник исключён');
          invalidateItems(ref, circle.id);
        }
    }
  }

  Future<void> _block(Circle circle, Member m) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      helpText: 'Заблокировать до',
      initialDate: now.add(const Duration(days: 7)),
      firstDate: now.add(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Заблокировать до ${formatDate(date)}?'),
        content: TextField(controller: reason, decoration: const InputDecoration(labelText: 'Причина (видна участнику)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Заблокировать')),
        ],
      ),
    );
    if (ok == true) {
      await _run(circle, () => _repo.block(circle.id, m.user.id, DateTime(date.year, date.month, date.day, 23, 59), reason.text.trim()), 'Участник заблокирован');
      invalidateItems(ref, circle.id);
    }
    reason.dispose();
  }

  Future<void> _leave(Circle circle) async {
    if (!await confirm(context, title: 'Выйти из «${circle.name}»?', text: 'Взятые вами позиции вернутся в общий список.', ok: 'Выйти', danger: true)) return;
    await _run(circle, () => _repo.leave(circle.id), 'Вы вышли из круга');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final circle = ref.watch(circleProvider);
    final me = ref.watch(authControllerProvider).valueOrNull;
    final membersAsync = ref.watch(membersProvider(circle.id));
    final pending = circle.canManageRequests ? ref.watch(joinRequestsProvider(circle.id)).valueOrNull?.length ?? 0 : 0;
    final inviteAsync = ref.watch(myInviteProvider(circle.id));
    final invite = inviteAsync.valueOrNull;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            _refresh(circle);
            ref.invalidate(joinRequestsProvider(circle.id));
            ref.invalidate(myInviteProvider(circle.id));
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 14, 16, bottomClearance(context) + 32),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(circle.name, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.4)),
                        Text('${circle.membersCount} уч. · валюта: ${currencyLabel(circle.currency)}', style: TextStyle(color: c.muted)),
                      ],
                    ),
                  ),
                  if (circle.isOwner)
                    IconButton.filledTonal(
                      tooltip: 'Настройки круга',
                      style: IconButton.styleFrom(backgroundColor: c.card),
                      onPressed: () => showCircleSettings(context, circle),
                      icon: const Icon(Icons.tune_rounded),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: c.heroBox(context.shape.cardLike(24)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('Пригласить в круг', style: TextStyle(color: c.heroFg, fontWeight: FontWeight.w800, fontSize: 15))),
                        if (invite != null)
                          Text(
                            'до ${formatDay(invite.expiresAt)}${invite.usesCount > 0 ? ' · вошли: ${invite.usesCount}' : ''}',
                            style: TextStyle(color: c.heroMuted, fontWeight: FontWeight.w700, fontSize: 12),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Пригласить может любой участник. В круг человек попадёт, когда владелец или администратор примет заявку.',
                      style: TextStyle(color: c.heroMuted, fontSize: 12.5),
                    ),
                    const SizedBox(height: 12),
                    if (inviteAsync.isLoading && invite == null)
                      const SizedBox(height: 52, child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                    else if (invite == null)
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: c.heroFg, foregroundColor: c.hero, minimumSize: const Size.fromHeight(48)),
                        onPressed: _inviteBusy ? null : () => _newInvite(circle, null),
                        child: const Text('Создать приглашение'),
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              height: 52,
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              decoration: BoxDecoration(color: c.heroChip, borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
                              child: SelectableText(invite.code, style: TextStyle(color: c.heroFg, fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: 3)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filled(
                            tooltip: 'Скопировать код',
                            style: IconButton.styleFrom(backgroundColor: c.heroChip, foregroundColor: c.heroFg, fixedSize: const Size(52, 52)),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: invite.code));
                              showMessage('Код скопирован');
                            },
                            icon: const Icon(Icons.copy_rounded),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filled(
                            tooltip: 'Отправить ссылку',
                            style: IconButton.styleFrom(backgroundColor: c.heroFg, foregroundColor: c.hero, fixedSize: const Size(52, 52)),
                            onPressed: () => AppLockGuard.run(
                              () => Share.share('Присоединяйтесь к кругу «${circle.name}» в приложении «Харид»: ${invite.link}\nКод: ${invite.code}'),
                            ),
                            icon: const Icon(Icons.ios_share_rounded),
                          ),
                        ],
                      ),
                    if (invite != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(foregroundColor: c.heroFg, padding: const EdgeInsets.only(top: 8)),
                          onPressed: _inviteBusy ? null : () => _newInvite(circle, invite),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Новый код'),
                        ),
                      ),
                  ],
                ),
              ),
              if (pending > 0) ...[
                const SizedBox(height: 10),
                Material(
                  color: c.warn,
                  borderRadius: BorderRadius.circular(context.shape.cardLike(16)),
                  child: ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
                    leading: Icon(Icons.how_to_reg_outlined, color: c.warnInk),
                    title: Text('Заявки на вступление: $pending', style: TextStyle(color: c.warnInk, fontWeight: FontWeight.w800)),
                    trailing: Icon(Icons.chevron_right_rounded, color: c.warnInk),
                    onTap: () => pushOverMenu<void>(context, (_) => const JoinRequestsScreen()),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              CardBox(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(Icons.event_repeat_rounded, color: c.accInk),
                      title: const Text('Повторяющиеся покупки', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('Хлеб каждый день, интернет раз в месяц', style: TextStyle(color: c.muted, fontSize: 12.5)),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => pushOverMenu<void>(context, (_) => const RecurringScreen()),
                    ),
                    if (circle.trackBalances || circle.isOwner)
                      ListTile(
                        leading: Icon(Icons.balance_rounded, color: c.accInk),
                        title: const Text('Кто кому должен', style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          circle.trackBalances ? 'Общие расходы поровну' : 'Выключено',
                          style: TextStyle(color: c.muted, fontSize: 12.5),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => pushOverMenu<void>(context, (_) => const BalancesScreen()),
                      ),
                  ],
                ),
              ),
              SectionLabel('Участники', trailing: circle.isOwner ? Text('Отчёты', style: TextStyle(color: c.muted, fontSize: 12, fontWeight: FontWeight.w700)) : null),
              membersAsync.when(
                loading: () => const Padding(padding: EdgeInsets.all(24), child: LoadingView()),
                error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(membersProvider(circle.id))),
                data: (members) => CardBox(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Column(
                    children: [
                      for (final (i, m) in members.indexed) ...[
                        if (i > 0) const Divider(indent: 16, endIndent: 16),
                        _MemberRow(
                          member: m,
                          isMe: m.user.id == me?.id,
                          canToggleReports: circle.isOwner && m.role != 'owner',
                          onReports: (v) => _run(circle, () => _repo.setReports(circle.id, m.user.id, v)),
                          onTap: m.user.id == me?.id ? null : () => _memberActions(circle, m),
                          onAlias: m.user.id == me?.id ? null : () => showAliasSheet(context, ref, m.user),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Подпись (Мама, Брат…) видите только вы. Доступ к отчётам не даёт права приглашать или исключать.',
                style: TextStyle(color: c.muted, fontSize: 12.5),
              ),
              if (!circle.isOwner) ...[
                const SizedBox(height: 16),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: c.danger),
                  onPressed: () => _leave(circle),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Выйти из круга'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.isMe,
    required this.canToggleReports,
    required this.onReports,
    this.onTap,
    this.onAlias,
  });

  final Member member;
  final bool isMe;
  final bool canToggleReports;
  final ValueChanged<bool> onReports;
  final VoidCallback? onTap;
  final VoidCallback? onAlias;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final u = member.user;
    final parts = <String>[
      if (member.role == 'owner') 'владелец' else if (member.role == 'admin') 'администратор',
      if (!isMe && u.alias != null) 'в профиле: ${u.name}',
      if (!isMe && u.alias == null) 'подпись не задана',
      if (member.canViewReports && member.role != 'owner') 'видит отчёты',
    ];
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: Avatar(letter: u.initial, size: 42, seed: u.id),
      title: Row(
        children: [
          Flexible(child: Text(u.displayName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
          if (member.isBlocked) ...[const SizedBox(width: 6), Pill('заблокирован', bg: c.dangerSoft, fg: c.danger)],
        ],
      ),
      subtitle: Text(
        member.isBlocked && member.blockedUntil != null ? 'до ${formatDate(member.blockedUntil!)}' : parts.join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c.muted, fontSize: 12.5),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onAlias != null)
            IconButton(tooltip: 'Изменить подпись', onPressed: onAlias, icon: const Icon(Icons.edit_outlined, size: 19)),
          if (canToggleReports)
            Switch(value: member.canViewReports, onChanged: onReports)
          else if (member.role == 'owner')
            Pill('Владелец', bg: c.accSoft, fg: c.accInk),
        ],
      ),
    );
  }
}

/// «Как вы его называете?» — a personal label only the current user sees.
Future<void> showAliasSheet(BuildContext context, WidgetRef ref, Person person) {
  final controller = TextEditingController(text: person.alias ?? '');
  return showAppSheet<void>(
    context,
    title: 'Как вы называете ${person.name}?',
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = ctx.colors;
        Future<void> save(String? alias) async {
          final repo = ref.read(circlesRepositoryProvider);
          if (alias == null || alias.isEmpty) {
            await repo.deleteAlias(person.id);
          } else {
            await repo.setAlias(person.id, alias);
          }
          ref.invalidate(membersProvider);
          ref.invalidate(sharedItemsProvider);
          ref.invalidate(myItemsProvider);
          if (ctx.mounted) Navigator.pop(ctx);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Подпись видите только вы. Она появится в списках, отчётах и уведомлениях.', style: TextStyle(color: c.muted)),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              maxLength: 50,
              decoration: const InputDecoration(labelText: 'Подпись для вас', counterText: ''),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final label in ['Папа', 'Мама', 'Брат', 'Сестра', 'Сын', 'Дочь', 'Муж', 'Жена', 'Дедушка', 'Бабушка'])
                  ChoicePill(
                    label: label,
                    selected: controller.text == label,
                    onTap: () => setState(() => controller.text = label),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => save(null).catchError(showError),
                    child: const Text('По имени'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: BusyButton(label: 'Сохранить', onPressed: () => save(controller.text.trim()))),
              ],
            ),
          ],
        );
      },
    ),
  );
}

/// Pending join requests for the owner and admins.
class JoinRequestsScreen extends ConsumerWidget {
  const JoinRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final circle = ref.watch(circleProvider);
    final async = ref.watch(joinRequestsProvider(circle.id));

    Future<void> decide(JoinRequest r, bool approve) async {
      try {
        await ref.read(circlesRepositoryProvider).decide(circle.id, r.id, approve);
        ref.invalidate(joinRequestsProvider(circle.id));
        ref.invalidate(membersProvider(circle.id));
        ref.invalidate(circlesProvider);
        showMessage(approve ? '${r.user.displayName} теперь в круге' : 'Заявка отклонена');
      } catch (e) {
        showError(ApiError.from(e));
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Заявки на вступление')),
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(joinRequestsProvider(circle.id))),
        data: (list) => list.isEmpty
            ? const EmptyView(icon: Icons.how_to_reg_outlined, title: 'Новых заявок нет')
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final r in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: CardBox(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Avatar(letter: r.user.initial, seed: r.user.id),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(r.user.displayName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                                      Text('хочет вступить · ${formatDay(r.createdAt)}', style: TextStyle(color: c.muted, fontSize: 12.5)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), foregroundColor: c.danger),
                                    onPressed: () => decide(r, false),
                                    child: const Text('Отклонить'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: FilledButton(
                                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                                    onPressed: () => decide(r, true),
                                    child: const Text('Принять'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
