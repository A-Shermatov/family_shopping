import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../auth/auth_controller.dart';
import 'circles_data.dart';

/// No circle yet (or adding another): create a circle or join one by invite code.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.addingAnother = false});

  final bool addingAnother;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _name = TextEditingController(text: 'Семья');
  final _code = TextEditingController();
  String _currency = 'TJS';

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final circle = await ref.read(circlesRepositoryProvider).create(_name.text.trim(), _currency);
    await ref.read(currentCircleIdProvider.notifier).select(circle.id);
    ref.invalidate(circlesProvider);
    if (widget.addingAnother && mounted) context.go('/list');
  }

  Future<void> _join() async {
    final request = await ref.read(circlesRepositoryProvider).join(_code.text.trim());
    _code.clear();
    ref.invalidate(myJoinRequestsProvider);
    showMessage('Заявка в «${request.circleName}» отправлена. Ждём, когда её примут.');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final me = ref.watch(authControllerProvider).valueOrNull;
    final requests = ref.watch(myJoinRequestsProvider).valueOrNull ?? const [];
    final pending = requests.where((r) => r.status == 'pending').toList();

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: widget.addingAnother,
        title: Text(widget.addingAnother ? 'Новый круг' : 'Добро пожаловать${me == null ? '' : ', ${me.name}'}'),
        actions: [
          if (!widget.addingAnother)
            TextButton(onPressed: () => ref.read(authControllerProvider.notifier).logout(), child: const Text('Выйти')),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(myJoinRequestsProvider);
          ref.invalidate(circlesProvider);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (!widget.addingAnother)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  'Круг — это семья или компания, с которой вы ведёте общий список покупок и расходы.',
                  style: TextStyle(color: c.muted, fontSize: 15),
                ),
              ),
            if (pending.isNotEmpty) ...[
              const SectionLabel('Ожидают одобрения'),
              for (final r in pending)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: CardBox(
                    color: c.warn,
                    child: Row(
                      children: [
                        Icon(Icons.hourglass_top_rounded, color: c.warnInk),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '«${r.circleName}» — заявка от ${formatDay(r.createdAt)}',
                            style: TextStyle(color: c.warnInk, fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            try {
                              await ref.read(circlesRepositoryProvider).cancelRequest(r.id);
                              ref.invalidate(myJoinRequestsProvider);
                            } catch (e) {
                              showError(e);
                            }
                          },
                          child: const Text('Отменить'),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
            ],
            CardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Создать круг', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text('Вы станете владельцем и сможете пригласить родных.', style: TextStyle(color: c.muted)),
                  const SizedBox(height: 14),
                  TextField(controller: _name, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Название')),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: [
                      for (final code in ['TJS', 'RUB', 'USD']) ButtonSegment(value: code, label: Text('$code ${currencyLabel(code)}')),
                    ],
                    selected: {_currency},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => setState(() => _currency = s.first),
                  ),
                  const SizedBox(height: 14),
                  BusyButton(label: 'Создать', onPressed: _create),
                ],
              ),
            ),
            const SizedBox(height: 12),
            CardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Вступить по приглашению', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text('Попросите код у любого участника круга.', style: TextStyle(color: c.muted)),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 3),
                    decoration: const InputDecoration(labelText: 'Код приглашения', hintText: 'ABC-123'),
                  ),
                  const SizedBox(height: 14),
                  BusyButton(label: 'Отправить заявку', onPressed: _join),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
