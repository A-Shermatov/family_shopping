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
import 'features/circles/circles_data.dart';
import 'features/items/items_data.dart';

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

class _FamilyAppState extends ConsumerState<FamilyApp> {
  StreamSubscription<PushTarget>? _taps;

  @override
  void initState() {
    super.initState();
    _taps = ref.read(pushServiceProvider).taps.stream.listen(_openFromPush);
  }

  @override
  void dispose() {
    _taps?.cancel();
    super.dispose();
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
    return MaterialApp.router(
      title: 'Семейный трекер',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: scaffoldMessengerKey,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ref.watch(themeModeProvider),
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
    );
  }
}
