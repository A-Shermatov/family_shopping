import 'package:flutter/material.dart';

import '../api/api_error.dart';
import '../providers.dart';
import '../theme/app_theme.dart';

/// Shows an API error (or any exception) as a snackbar.
void showError(Object error) => showMessage(ApiError.from(error).message);

class CardBox extends StatelessWidget {
  const CardBox({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color, this.radius});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  /// Null: the card radius from the theme (set in the admin panel).
  final double? radius;

  @override
  Widget build(BuildContext context) {
    // Material, not a coloured Container: a ListTile inside paints its ink on the nearest Material.
    return Material(
      color: color ?? context.colors.card,
      borderRadius: BorderRadius.circular(radius ?? context.shape.card),
      child: Padding(padding: padding, child: child),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: .8, color: context.colors.muted),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.letter, this.size = 40, this.seed = 0});

  final String letter;
  final double size;
  final int seed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const lightPairs = [(0xFFDCF2E6, 0xFF0B6646), (0xFFFFE3B8, 0xFF7A4300), (0xFFECE9FF, 0xFF4A3FC4), (0xFFE3ECFF, 0xFF2456B8)];
    const darkPairs = [(0xFF16372A, 0xFF7FE6B3), (0xFF3A2C14, 0xFFFFC96B), (0xFF27244F, 0xFFB9B2FF), (0xFF1C2B47, 0xFF8DB4FF)];
    final pair = (dark ? darkPairs : lightPairs)[seed.abs() % 4];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: Color(pair.$1), shape: BoxShape.circle),
      child: Text(letter, style: TextStyle(color: Color(pair.$2), fontWeight: FontWeight.w800, fontSize: size * .38)),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, required this.bg, required this.fg, this.icon});

  final String text;
  final Color bg;
  final Color fg;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(7)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: fg), const SizedBox(width: 3)],
          Text(text, style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

/// Rounded selectable chip used for filters, categories and quick choices.
class ChoicePill extends StatelessWidget {
  const ChoicePill({super.key, required this.label, required this.selected, required this.onTap, this.dot});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: selected ? c.acc : c.card,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dot != null) ...[
                Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: selected ? c.accFg : c.text,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RoundCheck extends StatelessWidget {
  const RoundCheck({super.key, required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: checked ? c.acc : Colors.transparent,
        border: Border.all(color: checked ? c.acc : c.line, width: 2),
      ),
      child: checked ? Icon(Icons.check_rounded, size: 16, color: c.accFg) : null,
    );
  }
}

/// [RoundCheck] with its own tap target (44 × 44), so a list row can open
/// something else on tap while only the check selects it.
class SelectCheck extends StatelessWidget {
  const SelectCheck({super.key, required this.checked, required this.onTap, this.label});

  final bool checked;
  final VoidCallback? onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: checked,
      button: true,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox(width: 40, height: 44, child: Center(child: RoundCheck(checked: checked))),
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});

  @override
  Widget build(BuildContext context) => const Center(child: CircularProgressIndicator());
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 40, color: context.colors.muted),
            const SizedBox(height: 12),
            Text(ApiError.from(error).message, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              TextButton(onPressed: onRetry, child: const Text('Повторить')),
            ],
          ],
        ),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.icon, required this.title, this.subtitle});

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: c.accSoft, borderRadius: BorderRadius.circular(context.shape.cardLike(20))),
            child: Icon(icon, color: c.accInk, size: 30),
          ),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(subtitle!, textAlign: TextAlign.center, style: TextStyle(color: c.muted)),
          ],
        ],
      ),
    );
  }
}

/// A primary button that shows a spinner while [onPressed] runs.
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.icon});

  final String label;
  final Future<void> Function()? onPressed;
  final IconData? icon;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy || widget.onPressed == null) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } catch (e) {
      showError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return FilledButton(
      onPressed: widget.onPressed == null ? null : _run,
      child: _busy
          ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: c.accFg))
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.icon != null) ...[Icon(widget.icon, size: 20), const SizedBox(width: 8)],
                Flexible(child: Text(widget.label, overflow: TextOverflow.ellipsis)),
              ],
            ),
    );
  }
}

/// Height the floating bottom menu takes over a tab's screen, system navigation bar and
/// «Нет связи» line included. Outside the tabs it is only the system bar. Content and buttons
/// at the bottom of a screen keep this much clear, so no phone hides them under the menu.
double bottomClearance(BuildContext context) => MediaQuery.paddingOf(context).bottom;

/// Bottom padding for a tab's floating button: just above the menu (the button keeps its own 16).
double fabLift(BuildContext context) => (bottomClearance(context) - 8).clamp(0, double.infinity).toDouble();

/// Opens a detail screen over the whole app (the bottom menu hides), so its buttons stay visible.
Future<T?> pushOverMenu<T>(BuildContext context, WidgetBuilder builder) =>
    Navigator.of(context, rootNavigator: true).push<T>(MaterialPageRoute<T>(builder: builder));

/// Bottom sheet for menus and pickers: never taller than the screen, scrolls
/// when it has many rows, and keeps clear of the system navigation bar.
Future<T?> showMenuSheet<T>(BuildContext context, {required WidgetBuilder builder}) {
  return showModalBottomSheet<T>(
    context: context,
    // Above the app's bottom menu: from a tab's own navigator the sheet would slide under it.
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
    builder: (ctx) => SingleChildScrollView(
      child: SafeArea(
        top: false,
        child: Padding(padding: const EdgeInsets.only(bottom: 8), child: builder(ctx)),
      ),
    ),
  );
}

/// Bottom-sheet scaffold with a title row and close button.
Future<T?> showAppSheet<T>(BuildContext context, {required String title, required Widget Function(BuildContext) builder}) {
  return showModalBottomSheet<T>(
    context: context,
    // Above the app's bottom menu: from a tab's own navigator the sheet would slide under it.
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewPadding.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800))),
                IconButton(
                  tooltip: 'Закрыть',
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            builder(ctx),
          ],
        ),
      ),
    ),
  );
}

Future<bool> confirm(BuildContext context, {required String title, String? text, String ok = 'Да', bool danger = false}) async {
  final c = context.colors;
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: text == null ? null : Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: danger ? TextButton.styleFrom(foregroundColor: c.danger) : null,
          child: Text(ok),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Two or three tabs in one rounded bar, like «Чеки / Что купили» or «Расходы / Приходы».
class SegmentSwitch extends StatelessWidget {
  const SegmentSwitch({super.key, required this.labels, required this.selected, required this.onSelect});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.sunk, borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Material(
                color: i == selected ? c.acc : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onSelect(i),
                  child: SizedBox(
                    height: 40,
                    child: Center(
                      child: Text(
                        labels[i],
                        style: TextStyle(
                          color: i == selected ? c.accFg : c.text,
                          fontWeight: i == selected ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
