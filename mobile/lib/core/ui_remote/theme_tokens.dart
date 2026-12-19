import 'package:flutter/painting.dart';

/// The app's look as the server publishes it (admin panel → «Дизайн»).
///
/// Parsing is forgiving: an unknown colour token, a badly written colour or an
/// unknown font is skipped and the app keeps its built-in value for it, so a
/// mistake on the server can never break the app.

/// What the app understands of the server's settings: 1 theme, 2 «Обзор» from blocks,
/// 3 bottom menu, banners on other screens, links and show conditions.
/// Bumped when the app learns a new block type or action.
const uiSchemaVersion = 3;

/// Font keys the server may send, mapped to Google Fonts family names.
const uiFonts = <String, String>{
  'manrope': 'Manrope',
  'inter': 'Inter',
  'nunito': 'Nunito',
  'rubik': 'Rubik',
  'montserrat': 'Montserrat',
  'open_sans': 'Open Sans',
  'roboto': 'Roboto',
};

/// "#RRGGBB" or "#RRGGBBAA" (alpha last, as in CSS) → Color. Anything else → null.
Color? parseHexColor(Object? value) {
  if (value is! String) return null;
  final match = RegExp(r'^#([0-9a-fA-F]{6})([0-9a-fA-F]{2})?$').firstMatch(value.trim());
  if (match == null) return null;
  final rgb = int.parse(match.group(1)!, radix: 16);
  final alpha = match.group(2) == null ? 0xFF : int.parse(match.group(2)!, radix: 16);
  return Color((alpha << 24) | rgb);
}

class ThemeRadii {
  const ThemeRadii({this.card = 20, this.field = 14, this.button = 18, this.sheet = 30});

  final double card, field, button, sheet;

  factory ThemeRadii.fromJson(Object? json) {
    if (json is! Map) return const ThemeRadii();
    double read(String key, double fallback) {
      final v = json[key];
      return v is num ? v.toDouble().clamp(0, 40) : fallback;
    }

    return ThemeRadii(
      card: read('card', 20),
      field: read('field', 14),
      button: read('button', 18),
      sheet: read('sheet', 30),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ThemeRadii && other.card == card && other.field == field && other.button == button && other.sheet == sheet;

  @override
  int get hashCode => Object.hash(card, field, button, sheet);
}

class ThemeTokens {
  const ThemeTokens({
    this.font = 'manrope',
    this.radii = const ThemeRadii(),
    this.light = const {},
    this.dark = const {},
  });

  /// The app's own look: what it shows before the server answers, or without a server.
  static const builtIn = ThemeTokens();

  /// A key of [uiFonts].
  final String font;
  final ThemeRadii radii;

  /// Only the colours the server changed, by token name (`acc`, `bg`, …).
  final Map<String, Color> light, dark;

  String get fontFamily => uiFonts[font] ?? uiFonts['manrope']!;

  factory ThemeTokens.fromJson(Object? json) {
    if (json is! Map) return builtIn;
    final colors = json['colors'];
    Map<String, Color> read(Object? map) {
      if (map is! Map) return const {};
      return {
        for (final e in map.entries)
          if (e.key is String && parseHexColor(e.value) != null) e.key as String: parseHexColor(e.value)!,
      };
    }

    final font = json['font'];
    return ThemeTokens(
      font: font is String && uiFonts.containsKey(font) ? font : 'manrope',
      radii: ThemeRadii.fromJson(json['radius']),
      light: read(colors is Map ? colors['light'] : null),
      dark: read(colors is Map ? colors['dark'] : null),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ThemeTokens &&
      other.font == font &&
      other.radii == radii &&
      _sameColors(other.light, light) &&
      _sameColors(other.dark, dark);

  @override
  int get hashCode => Object.hash(font, radii, Object.hashAllUnordered(light.entries.map((e) => Object.hash(e.key, e.value))),
      Object.hashAllUnordered(dark.entries.map((e) => Object.hash(e.key, e.value))));

  static bool _sameColors(Map<String, Color> a, Map<String, Color> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
}
