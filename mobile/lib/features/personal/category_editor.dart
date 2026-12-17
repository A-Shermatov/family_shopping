import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';

/// Name, icon, colour and optional monthly limit of a category.
///
/// Used inline in the expense sheet («+ Новая» without leaving it) and as its
/// own sheet in «Ещё → Категории».
class CategoryEditor extends StatefulWidget {
  const CategoryEditor({
    super.key,
    required this.currency,
    required this.onSave,
    this.initial,
    this.onCancel,
    this.saveLabel = 'Сохранить',
    this.offerQuickButton = false,
  });

  final Category? initial;
  final String currency;
  final String saveLabel;

  /// Shows «Быстрая кнопка на главной»; its value comes back as the second argument.
  final bool offerQuickButton;
  final Future<void> Function(Json body, bool quickButton) onSave;
  final VoidCallback? onCancel;

  @override
  State<CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<CategoryEditor> {
  late final _name = TextEditingController(text: widget.initial?.name);
  late final _limit = TextEditingController(text: formatMoney(widget.initial?.monthlyLimit, compact: true));
  late String _icon = widget.initial?.icon ?? 'food';
  late String _color = widget.initial?.color?.toUpperCase() ?? categoryPalette.first;
  bool _quick = false;

  @override
  void dispose() {
    _name.dispose();
    _limit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) throw const ApiError('validation', 'Введите название');
    final limit = moneyForApi(_limit.text);
    await widget.onSave({
      'name': name,
      'icon': _icon,
      'color': _color,
      'monthly_limit': limit == null || (parseMoney(limit) ?? 0) <= 0 ? null : limit,
    }, _quick);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final b = Theme.of(context).brightness;
    final preview = categoryStyle(_icon, _color, b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _name,
          autofocus: widget.initial == null,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Название',
            hintText: 'Спортзал, проездной, обед…',
            prefixIcon: Padding(
              padding: const EdgeInsets.all(8),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: preview.bg, borderRadius: BorderRadius.circular(11)),
                child: Icon(categoryIcon(_icon), color: preview.fg, size: 19),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('Значок', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700, fontSize: 12.5)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final key in categoryIconKeys)
              _Pick(
                selected: key == _icon,
                onTap: () => setState(() => _icon = key),
                label: 'Значок',
                child: Icon(categoryIcon(key), size: 20, color: c.text),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Цвет', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700, fontSize: 12.5)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hex in categoryPalette)
              Builder(builder: (context) {
                final s = categoryStyle(null, hex, b);
                return _Pick(
                  round: true,
                  selected: hex == _color,
                  onTap: () => setState(() => _color = hex),
                  label: 'Цвет',
                  bg: s.bg,
                  child: Container(width: 16, height: 16, decoration: BoxDecoration(color: s.fg, shape: BoxShape.circle)),
                );
              }),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _limit,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: InputDecoration(
            labelText: 'Лимит в месяц, ${currencyLabel(widget.currency)}',
            hintText: 'Необязательно · предупредим при 80%',
          ),
        ),
        if (widget.offerQuickButton)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _quick,
            onChanged: (v) => setState(() => _quick = v ?? false),
            title: const Text('Быстрая кнопка на главной', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('С суммой этого расхода — дальше в одно касание', style: TextStyle(color: c.muted, fontSize: 12)),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            if (widget.onCancel != null) ...[
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: widget.onCancel,
                  child: const Text('Отмена'),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(flex: 2, child: BusyButton(label: widget.saveLabel, onPressed: _save)),
          ],
        ),
      ],
    );
  }
}

class _Pick extends StatelessWidget {
  const _Pick({required this.selected, required this.onTap, required this.child, required this.label, this.round = false, this.bg});

  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final String label;
  final bool round;
  final Color? bg;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shape = round
        ? CircleBorder(side: BorderSide(color: selected ? c.text : Colors.transparent, width: 2.5))
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: selected ? c.acc : Colors.transparent, width: 2),
          );
    return Semantics(
      label: label,
      selected: selected,
      button: true,
      child: Material(
        color: bg ?? c.sunk,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: SizedBox(width: 44, height: 44, child: Center(child: child)),
        ),
      ),
    );
  }
}
