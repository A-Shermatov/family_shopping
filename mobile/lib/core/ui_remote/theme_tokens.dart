import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// The app's look as the server publishes it (admin panel → «Дизайн»).
///
/// Parsing is forgiving: an unknown colour token, a badly written colour or an
/// unknown font is skipped and the app keeps its built-in value for it, so a
/// mistake on the server can never break the app.

/// What the app understands of the server's settings: 1 theme, 2 «Обзор» from blocks,
/// 3 bottom menu, banners on other screens, links and show conditions,
/// 4 screen texts, notice about works, update request, announcement.
/// Bumped when the app learns a new block type or action.
const uiSchemaVersion = 4;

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

/// A two-colour gradient from the server. Angle as in CSS: 0 = bottom to top, 90 = left to right.
class UiGradient {
  const UiGradient(this.from, this.to, {this.angle = 135});

  final Color from, to;
  final int angle;

  static UiGradient? fromJson(Object? json) {
    if (json is! Map) return null;
    final from = parseHexColor(json['from']);
    final to = parseHexColor(json['to']);
    if (from == null || to == null) return null;
    final angle = json['angle'];
    return UiGradient(from, to, angle: angle is int ? angle % 360 : 135);
  }

  /// The same gradient for Flutter: CSS angle → begin/end points on the box's edges.
  LinearGradient get linear {
    final rad = angle * math.pi / 180;
    final dx = math.sin(rad), dy = -math.cos(rad);
    // Stretch so the line reaches the box's corners, as CSS does.
    final k = 1 / math.max(dx.abs(), dy.abs());
    return LinearGradient(
      begin: Alignment(-dx * k, -dy * k),
      end: Alignment(dx * k, dy * k),
      colors: [from, to],
    );
  }

  /// Text on this gradient: light on a dark one, dark on a light one.
  Color get foreground {
    final l = (from.computeLuminance() + to.computeLuminance()) / 2;
    return l > 0.45 ? const Color(0xFF16201A) : const Color(0xFFFFFFFF);
  }

  @override
  bool operator ==(Object other) => other is UiGradient && other.from == from && other.to == to && other.angle == angle;

  @override
  int get hashCode => Object.hash(from, to, angle);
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
    this.lightGradients = const {},
    this.darkGradients = const {},
  });

  /// The app's own look: what it shows before the server answers, or without a server.
  static const builtIn = ThemeTokens();

  /// A key of [uiFonts].
  final String font;
  final ThemeRadii radii;

  /// Only the colours the server changed, by token name (`acc`, `bg`, …).
  final Map<String, Color> light, dark;

  /// Colours drawn as a gradient (for now only `hero`, the big coloured cards).
  final Map<String, UiGradient> lightGradients, darkGradients;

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

    final gradients = json['gradients'];
    Map<String, UiGradient> readGradients(Object? map) {
      if (map is! Map) return const {};
      return {
        for (final e in map.entries)
          if (e.key is String && UiGradient.fromJson(e.value) != null) e.key as String: UiGradient.fromJson(e.value)!,
      };
    }

    final font = json['font'];
    return ThemeTokens(
      font: font is String && uiFonts.containsKey(font) ? font : 'manrope',
      radii: ThemeRadii.fromJson(json['radius']),
      light: read(colors is Map ? colors['light'] : null),
      dark: read(colors is Map ? colors['dark'] : null),
      lightGradients: readGradients(gradients is Map ? gradients['light'] : null),
      darkGradients: readGradients(gradients is Map ? gradients['dark'] : null),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ThemeTokens &&
      other.font == font &&
      other.radii == radii &&
      _sameColors(other.light, light) &&
      _sameColors(other.dark, dark) &&
      _sameGradients(other.lightGradients, lightGradients) &&
      _sameGradients(other.darkGradients, darkGradients);

  @override
  int get hashCode => Object.hash(font, radii, Object.hashAllUnordered(light.entries.map((e) => Object.hash(e.key, e.value))),
      Object.hashAllUnordered(dark.entries.map((e) => Object.hash(e.key, e.value))), lightGradients.length, darkGradients.length);

  static bool _sameGradients(Map<String, UiGradient> a, Map<String, UiGradient> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  static bool _sameColors(Map<String, Color> a, Map<String, Color> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
}
