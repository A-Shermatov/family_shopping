import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../ui_remote/theme_tokens.dart';

/// Colours from the design mockup. Read them with `context.colors`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bg,
    required this.card,
    required this.sunk,
    required this.line,
    required this.text,
    required this.muted,
    required this.acc,
    required this.accFg,
    required this.accSoft,
    required this.accInk,
    required this.warn,
    required this.warnInk,
    required this.warnDot,
    required this.carry,
    required this.carryInk,
    required this.danger,
    required this.dangerSoft,
    required this.hero,
    required this.heroFg,
    required this.heroMuted,
    required this.heroChip,
    required this.scrim,
    required this.shadow,
    this.heroGradient,
  });

  final Color bg, card, sunk, line, text, muted;
  final Color acc, accFg, accSoft, accInk;
  final Color warn, warnInk, warnDot, carry, carryInk, danger, dangerSoft;
  final Color hero, heroFg, heroMuted, heroChip, scrim, shadow;

  /// Set from the server: the big coloured cards are a gradient instead of [hero].
  final LinearGradient? heroGradient;

  /// Background of a big coloured card: [hero], or its gradient when the server set one.
  BoxDecoration heroBox(double radius) =>
      BoxDecoration(color: hero, gradient: heroGradient, borderRadius: BorderRadius.circular(radius));

  static const light = AppColors(
    bg: Color(0xFFF2F5F1),
    card: Color(0xFFFFFFFF),
    sunk: Color(0xFFEEF2EE),
    line: Color(0xFFD6DED8),
    text: Color(0xFF16201A),
    muted: Color(0xFF5B6860),
    acc: Color(0xFF0F8A5F),
    accFg: Color(0xFFFFFFFF),
    accSoft: Color(0xFFDCF2E6),
    accInk: Color(0xFF0B6646),
    warn: Color(0xFFFFE8CF),
    warnInk: Color(0xFF8F4A00),
    warnDot: Color(0xFFF08A24),
    carry: Color(0xFFECE9FF),
    carryInk: Color(0xFF4A3FC4),
    danger: Color(0xFFB3261E),
    dangerSoft: Color(0xFFFDE8E6),
    hero: Color(0xFF0F8A5F),
    heroFg: Color(0xFFFFFFFF),
    heroMuted: Color(0xFFCFF0DF),
    heroChip: Color(0x2EFFFFFF),
    scrim: Color(0x73101814),
    shadow: Color(0x2416201A),
  );

  static const dark = AppColors(
    bg: Color(0xFF0E1411),
    card: Color(0xFF18201C),
    sunk: Color(0xFF222C27),
    line: Color(0xFF2E3A34),
    text: Color(0xFFEAF2ED),
    muted: Color(0xFF9CABA2),
    acc: Color(0xFF3DD68C),
    accFg: Color(0xFF06281A),
    accSoft: Color(0xFF16372A),
    accInk: Color(0xFF7FE6B3),
    warn: Color(0xFF3B2A14),
    warnInk: Color(0xFFFFC27A),
    warnDot: Color(0xFFF08A24),
    carry: Color(0xFF27244F),
    carryInk: Color(0xFFB9B2FF),
    danger: Color(0xFFFF8A80),
    dangerSoft: Color(0xFF3D1E1C),
    hero: Color(0xFF16372A),
    heroFg: Color(0xFFEAF2ED),
    heroMuted: Color(0xFF9FD9BC),
    heroChip: Color(0x1FFFFFFF),
    scrim: Color(0x99000000),
    shadow: Color(0x73000000),
  );

  /// These colours with the ones the server changed (by token name, see ThemeTokens).
  AppColors withTokens(Map<String, Color> t, [Map<String, UiGradient> gradients = const {}]) {
    if (t.isEmpty && gradients.isEmpty) return this;
    return AppColors(
      bg: t['bg'] ?? bg,
      card: t['card'] ?? card,
      sunk: t['sunk'] ?? sunk,
      line: t['line'] ?? line,
      text: t['text'] ?? text,
      muted: t['muted'] ?? muted,
      acc: t['acc'] ?? acc,
      accFg: t['accFg'] ?? accFg,
      accSoft: t['accSoft'] ?? accSoft,
      accInk: t['accInk'] ?? accInk,
      warn: t['warn'] ?? warn,
      warnInk: t['warnInk'] ?? warnInk,
      warnDot: t['warnDot'] ?? warnDot,
      carry: t['carry'] ?? carry,
      carryInk: t['carryInk'] ?? carryInk,
      danger: t['danger'] ?? danger,
      dangerSoft: t['dangerSoft'] ?? dangerSoft,
      hero: t['hero'] ?? hero,
      heroFg: t['heroFg'] ?? heroFg,
      heroMuted: t['heroMuted'] ?? heroMuted,
      heroChip: t['heroChip'] ?? heroChip,
      scrim: t['scrim'] ?? scrim,
      shadow: t['shadow'] ?? shadow,
      heroGradient: gradients['hero']?.linear ?? heroGradient,
    );
  }

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      bg: l(bg, other.bg),
      card: l(card, other.card),
      sunk: l(sunk, other.sunk),
      line: l(line, other.line),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      acc: l(acc, other.acc),
      accFg: l(accFg, other.accFg),
      accSoft: l(accSoft, other.accSoft),
      accInk: l(accInk, other.accInk),
      warn: l(warn, other.warn),
      warnInk: l(warnInk, other.warnInk),
      warnDot: l(warnDot, other.warnDot),
      carry: l(carry, other.carry),
      carryInk: l(carryInk, other.carryInk),
      danger: l(danger, other.danger),
      dangerSoft: l(dangerSoft, other.dangerSoft),
      hero: l(hero, other.hero),
      heroFg: l(heroFg, other.heroFg),
      heroMuted: l(heroMuted, other.heroMuted),
      heroChip: l(heroChip, other.heroChip),
      scrim: l(scrim, other.scrim),
      shadow: l(shadow, other.shadow),
      heroGradient: _lerpGradient(heroGradient, other.heroGradient, hero, other.hero, t),
    );
  }
}

/// A gradient appearing or going away fades from/to the plain colour instead of jumping.
LinearGradient? _lerpGradient(LinearGradient? a, LinearGradient? b, Color aColor, Color bColor, double t) {
  if (a == null && b == null) return null;
  LinearGradient flat(Color c, LinearGradient like) => LinearGradient(begin: like.begin, end: like.end, colors: [c, c]);
  return LinearGradient.lerp(a ?? flat(aColor, b!), b ?? flat(bColor, a!), t);
}

/// Corner radii set from the server (admin panel → «Дизайн»). Read them with `context.shape`.
@immutable
class AppShape extends ThemeExtension<AppShape> {
  const AppShape({this.card = 20, this.field = 14, this.button = 18, this.sheet = 30});

  final double card, field, button, sheet;

  factory AppShape.fromRadii(ThemeRadii r) => AppShape(card: r.card, field: r.field, button: r.button, sheet: r.sheet);

  /// A card-like surface drawn [r] round in the built-in look (card 20), following the admin's
  /// «Карточки»: 0 makes every such surface square, 30 makes it rounder in proportion.
  double cardLike(double r) => card * r / 20;

  @override
  AppShape copyWith() => this;

  @override
  AppShape lerp(ThemeExtension<AppShape>? other, double t) {
    if (other is! AppShape) return this;
    double l(double a, double b) => a + (b - a) * t;
    return AppShape(
      card: l(card, other.card),
      field: l(field, other.field),
      button: l(button, other.button),
      sheet: l(sheet, other.sheet),
    );
  }
}

extension AppColorsX on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
  AppShape get shape => Theme.of(this).extension<AppShape>() ?? const AppShape();
}

/// Category colours (background, foreground) by the category `icon` key from the API.
({Color bg, Color fg}) categoryColors(String? icon, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  const light = <String, (int, int)>{
    'milk': (0xFFE3ECFF, 0xFF2456B8),
    'bread': (0xFFFFF0D6, 0xFF8A5600),
    'wifi': (0xFFEFE6FF, 0xFF6A35C9),
    'drop': (0xFFDDF4F4, 0xFF0E6E6E),
    'wrench': (0xFFFFE5DE, 0xFFA8401F),
    'apple': (0xFFE5F4DC, 0xFF3D6E1E),
    'meat': (0xFFFDE3E1, 0xFFA3302A),
    'pill': (0xFFFFE5DE, 0xFFA8401F),
    'home': (0xFFE1EEFA, 0xFF22598C),
  };
  const darkMap = <String, (int, int)>{
    'milk': (0xFF1C2B47, 0xFF8DB4FF),
    'bread': (0xFF3A2C14, 0xFFFFC96B),
    'wifi': (0xFF2C2247, 0xFFC3A6FF),
    'drop': (0xFF123334, 0xFF7FDCDC),
    'wrench': (0xFF3D211A, 0xFFFF9F80),
    'apple': (0xFF1F3318, 0xFFA9DC8A),
    'meat': (0xFF3D1E1C, 0xFFFF9C94),
    'pill': (0xFF3D211A, 0xFFFF9F80),
    'home': (0xFF172A3D, 0xFF8EC2F0),
  };
  final pair = (dark ? darkMap : light)[icon] ??
      (dark ? (0xFF16372A, 0xFF7FE6B3) : (0xFFDCF2E6, 0xFF0B6646));
  return (bg: Color(pair.$1), fg: Color(pair.$2));
}

/// Colours a user can pick for their own categories (stored as the light «ink» hex).
const categoryPalette = ['#9A4A00', '#1F5FBF', '#7A5A00', '#6B4026', '#4A3FC4', '#A3245C', '#0B6A63', '#0B6646'];

/// Icons a user can pick for their own categories.
const categoryIconKeys = ['food', 'bus', 'car', 'coffee', 'phone', 'fun', 'gym', 'heart', 'gift', 'home', 'cart', 'study', 'clothes', 'pet'];

/// Soft background + ink for a category: its own colour if it has one, else by icon.
({Color bg, Color fg}) categoryStyle(String? icon, String? color, Brightness brightness) {
  const pairs = <String, (int, int, int, int)>{
    '#9A4A00': (0xFFFFE9D6, 0xFF9A4A00, 0xFF3A2A1A, 0xFFFFB36B),
    '#1F5FBF': (0xFFDDEBFF, 0xFF1F5FBF, 0xFF1B2B45, 0xFF8FB8FF),
    '#7A5A00': (0xFFFFF3C4, 0xFF7A5A00, 0xFF3A3216, 0xFFF3D36A),
    '#6B4026': (0xFFEFE3D9, 0xFF6B4026, 0xFF33271F, 0xFFE0B896),
    '#4A3FC4': (0xFFECE9FF, 0xFF4A3FC4, 0xFF27244F, 0xFFB9B2FF),
    '#A3245C': (0xFFFDE3EE, 0xFFA3245C, 0xFF3D1D2C, 0xFFFF9CC8),
    '#0B6A63': (0xFFD5F3F0, 0xFF0B6A63, 0xFF123635, 0xFF6FE0D7),
    '#0B6646': (0xFFDCF2E6, 0xFF0B6646, 0xFF16372A, 0xFF7FE6B3),
  };
  final p = pairs[color?.toUpperCase()];
  if (p == null) return categoryColors(icon, brightness);
  final dark = brightness == Brightness.dark;
  return (bg: Color(dark ? p.$3 : p.$1), fg: Color(dark ? p.$4 : p.$2));
}

IconData categoryIcon(String? icon, {bool service = false}) {
  switch (icon) {
    case 'milk':
      return Icons.local_drink_outlined;
    case 'bread':
      return Icons.bakery_dining_outlined;
    case 'wifi':
      return Icons.wifi_rounded;
    case 'drop':
      return Icons.water_drop_outlined;
    case 'wrench':
      return Icons.build_outlined;
    case 'apple':
      return Icons.eco_outlined;
    case 'meat':
      return Icons.set_meal_outlined;
    case 'pill':
      return Icons.medication_outlined;
    case 'home':
      return Icons.home_outlined;
    case 'car':
      return Icons.directions_car_outlined;
    case 'baby':
      return Icons.child_friendly_outlined;
    case 'soap':
      return Icons.soap_outlined;
    case 'food':
      return Icons.restaurant_outlined;
    case 'bus':
      return Icons.directions_bus_outlined;
    case 'coffee':
      return Icons.local_cafe_outlined;
    case 'phone':
      return Icons.smartphone_outlined;
    case 'fun':
      return Icons.celebration_outlined;
    case 'gym':
      return Icons.fitness_center_outlined;
    case 'heart':
      return Icons.favorite_border_rounded;
    case 'gift':
      return Icons.card_giftcard_outlined;
    case 'cart':
      return Icons.shopping_cart_outlined;
    case 'study':
      return Icons.school_outlined;
    case 'clothes':
      return Icons.checkroom_outlined;
    case 'pet':
      return Icons.pets_outlined;
    case 'salary':
      return Icons.work_outline_rounded;
    case 'debt':
      return Icons.handshake_outlined;
    case 'wallet':
      return Icons.account_balance_wallet_outlined;
    default:
      return service ? Icons.handyman_outlined : Icons.shopping_bag_outlined;
  }
}

/// The app's theme: built-in colours and shape, with whatever the server changed in [tokens].
ThemeData buildTheme(Brightness brightness, [ThemeTokens tokens = ThemeTokens.builtIn]) {
  final dark = brightness == Brightness.dark;
  final c = (dark ? AppColors.dark : AppColors.light)
      .withTokens(dark ? tokens.dark : tokens.light, dark ? tokens.darkGradients : tokens.lightGradients);
  final shape = AppShape.fromRadii(tokens.radii);
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: c.acc,
      brightness: brightness,
      primary: c.acc,
      onPrimary: c.accFg,
      surface: c.card,
      onSurface: c.text,
      error: c.danger,
    ),
    scaffoldBackgroundColor: c.bg,
    extensions: [c, shape],
  );
  final text = _textTheme(tokens.fontFamily, base.textTheme).apply(bodyColor: c.text, displayColor: c.text);
  final radius = BorderRadius.circular(shape.field);
  return base.copyWith(
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w800, fontSize: 22),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.sunk,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: c.acc, width: 2)),
      errorBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: c.danger, width: 1.5)),
      labelStyle: TextStyle(color: c.muted, fontWeight: FontWeight.w600),
      hintStyle: TextStyle(color: c.muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.acc,
        foregroundColor: c.accFg,
        minimumSize: const Size.fromHeight(56),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(shape.button)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.accInk,
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.text,
      contentTextStyle: TextStyle(color: c.bg, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.card,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(shape.sheet))),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.acc : c.line),
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    dividerTheme: DividerThemeData(color: c.sunk, thickness: 1, space: 1),
  );
}

TextTheme _textTheme(String family, TextTheme base) {
  try {
    return GoogleFonts.getTextTheme(family, base);
  } catch (_) {
    // A family this version of google_fonts doesn't know: keep the built-in font.
    return GoogleFonts.manropeTextTheme(base);
  }
}
