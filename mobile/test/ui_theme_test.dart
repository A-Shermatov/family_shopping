import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:family_shopping/core/ui_remote/theme_tokens.dart';
import 'package:family_shopping/core/ui_remote/ui_bundle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers GET /ui/bundle like the server: 304 when the ETag matches.
class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.body, this.etag);

  Map<String, dynamic> body;
  String etag;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final headers = {
      'etag': [etag],
      'content-type': ['application/json'],
    };
    if (options.headers['If-None-Match'] == etag) return ResponseBody.fromString('', 304, headers: headers);
    return ResponseBody.fromString(jsonEncode(body), 200, headers: headers);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('parseHexColor', () {
    test('reads #RRGGBB and #RRGGBBAA (alpha last)', () {
      expect(parseHexColor('#0F8A5F'), const Color(0xFF0F8A5F));
      expect(parseHexColor('#FFFFFF2E'), const Color(0x2EFFFFFF));
    });

    test('skips anything else', () {
      expect(parseHexColor('green'), isNull);
      expect(parseHexColor('#12345'), isNull);
      expect(parseHexColor(42), isNull);
      expect(parseHexColor(null), isNull);
    });
  });

  group('ThemeTokens.fromJson', () {
    test('keeps good values and drops broken ones', () {
      final t = ThemeTokens.fromJson({
        'font': 'inter',
        'radius': {'card': 12, 'field': 100, 'button': 'x'},
        'colors': {
          'light': {'acc': '#1F5FBF', 'bg': 'not-a-colour'},
          'dark': {'acc': '#8FB8FF'},
        },
      });
      expect(t.font, 'inter');
      expect(t.fontFamily, 'Inter');
      expect(t.radii.card, 12);
      expect(t.radii.field, 40); // clamped
      expect(t.radii.button, 18); // default
      expect(t.light, {'acc': const Color(0xFF1F5FBF)});
      expect(t.dark, {'acc': const Color(0xFF8FB8FF)});
    });

    test('an unknown font or a broken body gives the built-in look', () {
      expect(ThemeTokens.fromJson({'font': 'comic_sans'}).font, 'manrope');
      expect(ThemeTokens.fromJson('nonsense'), ThemeTokens.builtIn);
      expect(UiBundle.fromJson(null).revision, 0);
    });
  });

  test('changed tokens replace only their colours', () {
    final c = AppColors.light.withTokens({'acc': const Color(0xFF1F5FBF), 'unknown': const Color(0xFF000000)});
    expect(c.acc, const Color(0xFF1F5FBF));
    expect(c.bg, AppColors.light.bg);
    expect(identical(AppColors.dark.withTokens(const {}), AppColors.dark), isTrue);
  });

  testWidgets('buildTheme applies server colours and radii', (tester) async {
    final tokens = ThemeTokens.fromJson({
      'radius': {'card': 8, 'sheet': 12},
      'colors': {
        'dark': {'bg': '#000000'},
      },
    });
    final light = buildTheme(Brightness.light, tokens);
    final dark = buildTheme(Brightness.dark, tokens);
    expect(light.scaffoldBackgroundColor, AppColors.light.bg);
    expect(dark.scaffoldBackgroundColor, const Color(0xFF000000));
    expect(light.extension<AppShape>()!.card, 8);
    expect((light.bottomSheetTheme.shape! as RoundedRectangleBorder).borderRadius,
        const BorderRadius.vertical(top: Radius.circular(12)));
  });

  test('card-like surfaces follow «Карточки»: 0 is square everywhere', () {
    expect(const AppShape(card: 0).cardLike(24), 0);
    expect(const AppShape().cardLike(18), 18); // the built-in look stays as it was
    expect(const AppShape(card: 30).cardLike(24), 36);
  });

  group('gradients', () {
    test('the hero card gets a gradient only in the mode it was set for', () {
      final tokens = ThemeTokens.fromJson({
        'gradients': {
          'light': {
            'hero': {'from': '#0F8A5F', 'to': '#2B6CB0', 'angle': 90},
            'card': {'from': '#000000', 'to': '#FFFFFF'}, // unknown here, harmless
          },
          'dark': {
            'hero': {'from': 'red', 'to': '#000000'}, // broken: plain colour stays
          },
        },
      });
      final light = buildTheme(Brightness.light, tokens).extension<AppColors>()!;
      final dark = buildTheme(Brightness.dark, tokens).extension<AppColors>()!;
      expect(light.heroGradient!.colors, [const Color(0xFF0F8A5F), const Color(0xFF2B6CB0)]);
      expect(dark.heroGradient, isNull);
      expect(dark.heroBox(24).color, AppColors.dark.hero);
      // A new gradient is a new theme, so the app redraws.
      expect(tokens == ThemeTokens.fromJson(const {}), isFalse);
    });

    test('CSS angles: 90 goes left to right, 180 top to bottom', () {
      final ltr = const UiGradient(Color(0xFF000000), Color(0xFFFFFFFF), angle: 90).linear;
      expect((ltr.begin as Alignment).x, closeTo(-1, 1e-9));
      expect((ltr.begin as Alignment).y, closeTo(0, 1e-9));
      expect((ltr.end as Alignment).x, closeTo(1, 1e-9));
      final down = const UiGradient(Color(0xFF000000), Color(0xFFFFFFFF), angle: 180).linear;
      expect((down.begin as Alignment).y, closeTo(-1, 1e-9));
      expect((down.end as Alignment).y, closeTo(1, 1e-9));
      expect(const UiGradient(Color(0xFFFFE9A8), Color(0xFFFFFFFF)).foreground, const Color(0xFF16201A));
      expect(const UiGradient(Color(0xFF0B2E4F), Color(0xFF1F5FBF)).foreground, const Color(0xFFFFFFFF));
    });
  });

  group('UiRepository', () {
    const server = 'https://example.test/api/v1';
    const published = {
      'revision': 3,
      'schema': 1,
      'theme': {
        'font': 'rubik',
        'radius': {'card': 16, 'field': 14, 'button': 18, 'sheet': 30},
        'colors': {
          'light': {'acc': '#1F5FBF'},
          'dark': <String, String>{},
        },
      },
    };

    test('downloads, saves per server and then gets 304', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final fake = _FakeServer(Map.of(published), '"abc"');
      final repo = UiRepository(prefs, server, dio: Dio()..httpClientAdapter = fake);

      expect(repo.cached(), isNull);
      final first = await repo.fetch();
      expect(first!.revision, 3);
      expect(first.theme.font, 'rubik');
      expect(fake.requests.single.headers['X-UI-Schema'], '$uiSchemaVersion');

      expect(await repo.fetch(), isNull); // unchanged: 304
      expect(fake.requests.last.headers['If-None-Match'], '"abc"');
      expect(repo.cached()!.theme.light['acc'], const Color(0xFF1F5FBF));

      // Another server in settings: the saved theme isn't used there.
      final other = UiRepository(prefs, 'https://other.test/api/v1', dio: Dio()..httpClientAdapter = fake);
      expect(other.cached(), isNull);
    });

    test('no connection keeps the saved bundle', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = UiRepository(prefs, server, dio: Dio()..httpClientAdapter = _FakeServer(Map.of(published), '"abc"'));
      await repo.fetch();
      final offline = UiRepository(
        prefs,
        server,
        dio: Dio(BaseOptions(connectTimeout: const Duration(milliseconds: 1)))..httpClientAdapter = _Broken(),
      );
      expect(await offline.fetch(), isNull);
      expect(offline.cached()!.revision, 3);
    });
  });
}

class _Broken implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) =>
      Future.error(DioException.connectionError(requestOptions: options, reason: 'offline'));

  @override
  void close({bool force = false}) {}
}
