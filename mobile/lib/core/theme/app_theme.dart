import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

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
  });

  final Color bg, card, sunk, line, text, muted;
  final Color acc, accFg, accSoft, accInk;
  final Color warn, warnInk, warnDot, carry, carryInk, danger, dangerSoft;
  final Color hero, heroFg, heroMuted, heroChip, scrim, shadow;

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
    );
  }
}

extension AppColorsX on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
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
    default:
      return service ? Icons.handyman_outlined : Icons.shopping_bag_outlined;
  }
}

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? AppColors.dark : AppColors.light;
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
    extensions: [c],
  );
  final text = GoogleFonts.manropeTextTheme(base.textTheme).apply(bodyColor: c.text, displayColor: c.text);
  final radius = BorderRadius.circular(14);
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.acc : c.line),
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    dividerTheme: DividerThemeData(color: c.sunk, thickness: 1, space: 1),
  );
}
