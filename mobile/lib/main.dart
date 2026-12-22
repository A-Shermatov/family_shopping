import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/providers.dart';
import 'core/push/push_service.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/ui_remote/ui_bundle.dart';
import 'features/circles/circles_data.dart';
import 'features/items/items_data.dart';
import 'features/lock/lock_gate.dart';
import 'core/ui_remote/ui_content.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ru');
  final prefs = await SharedPreferences.getInstance();
  final firebaseReady = await PushService.initFirebase();
  runApp(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        firebaseReadyProvider.overrideWithValue(firebaseReady),
      ],
      child: const FamilyApp(),
    ),
  );
}

class FamilyApp extends ConsumerStatefulWidget {
  const FamilyApp({super.key});

  @override
  ConsumerState<FamilyApp> createState() => _FamilyAppState();
}

class _FamilyAppState extends ConsumerState<FamilyApp> with WidgetsBindingObserver {
  StreamSubscription<PushTarget>? _taps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _taps = ref.read(pushServiceProvider).taps.stream.listen(_openFromPush);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _taps?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back in the app: pick up a theme published in the admin panel meanwhile.
    if (state == AppLifecycleState.resumed) ref.read(uiBundleProvider.notifier).refresh();
  }

  Future<void> _openFromPush(PushTarget target) async {
    final circleId = target.circleId;
    if (target.type == 'join_decided') ref.invalidate(circlesProvider);
    if (circleId != null) {
      await ref.read(currentCircleIdProvider.notifier).select(circleId);
      invalidateItems(ref, circleId);
    }
    final router = ref.read(routerProvider);
    switch (target.type) {
      case 'join_request':
        router.push('/circle/requests');
      case 'items_taken' || 'items_bought' || 'item_urgent' || 'items_added' || 'join_decided':
        router.go('/list');
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final tokens = ref.watch(uiBundleProvider.select((b) => b.theme));
    return MaterialApp.router(
      title: 'Харид',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: scaffoldMessengerKey,
      theme: buildTheme(Brightness.light, tokens),
      darkTheme: buildTheme(Brightness.dark, tokens),
      themeMode: ref.watch(themeModeProvider),
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
      // The admin panel can require a newer build: then only «Обновите приложение» is shown.
      builder: (context, child) => UiUpdateGate(child: LockGate(child: child ?? const SizedBox.shrink())),
    );
  }
}
