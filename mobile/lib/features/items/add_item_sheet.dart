import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/offline.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../family/family_data.dart';
import 'items_data.dart';

/// «Новая заявка» / «Себе в список» / editing an existing item.
Future<void> showItemSheet(BuildContext context, Circle circle, {bool personal = false, Item? item}) {
  return showAppSheet<void>(
    context,
    title: item != null ? 'Изменить' : (personal ? 'Себе в список' : 'Новая заявка'),
    builder: (_) => _ItemForm(circle: circle, personal: personal, item: item),
  );
}

/// One line of a pasted list: «Молоко 2 л», «- Яйца 10», «3) Хлеб».
class ParsedLine {
  const ParsedLine(this.title, [this.quantity, this.unit]);

  final String title;
  final String? quantity;
  final String? unit;

  static final _bullet = RegExp(r'^\s*(?:[-*•–—]|\d+[.)])\s+');
  static final _tail = RegExp(r'^(.+?)\s+[xх×]?\s*(\d+(?:[.,]\d+)?)\s*([^\d\s.,]{1,6})?\.?$', caseSensitive: false);

  static List<ParsedLine> parse(String text) {
    final out = <ParsedLine>[];
    for (var line in text.split(RegExp(r'[\n;]'))) {
      line = line.replaceFirst(_bullet, '').trim();
      if (line.isEmpty) continue;
      final m = _tail.firstMatch(line);
      if (m == null) {
        out.add(ParsedLine(line));
      } else {
        out.add(ParsedLine(m.group(1)!.trim(), m.group(2)!.replaceAll(',', '.'), m.group(3)));
      }
    }
    return out;
  }

  String get label {
    final q = quantity == null ? '' : ' · ${formatQuantity(quantity)}${unit == null ? '' : ' $unit'}';
    return '$title$q';
  }
}

class _ItemForm extends ConsumerStatefulWidget {
  const _ItemForm({required this.circle, required this.personal, this.item});

  final Circle circle;
  final bool personal;
  final Item? item;

  @override
  ConsumerState<_ItemForm> createState() => _ItemFormState();
}

class _Draft {
  _Draft(this.body, this.label);

  final Map<String, dynamic> body;
  final String label;
}

class _ItemFormState extends ConsumerState<_ItemForm> {
  late final _title = TextEditingController(text: widget.item?.title);
  late final _qty = TextEditingController(text: formatQuantity(widget.item?.quantity));
  late final _unit = TextEditingController(text: widget.item?.unit);
  late final _price = TextEditingController(
    text: formatMoney(widget.item?.unitPrice ?? widget.item?.price, compact: true),
  );
  late final _place = TextEditingController(text: widget.item?.preferredPlace);
  late final _note = TextEditingController(text: widget.item?.note);
  final _bulk = TextEditingController();
  final _titleFocus = FocusNode();
  late bool _personal = widget.personal;
  late String _type = widget.item?.itemType ?? 'product';
  late int? _categoryId = widget.item?.category?.id;
  late bool _urgent = widget.item?.isUrgent ?? false;

  /// true — the price field is per unit; false — for the whole line.
  late bool _perUnit = widget.item?.unitPrice != null;
  bool _listMode = false;
  final List<_Draft> _drafts = [];

  /// null — once; 'day' / 'week' / 'month' — repeat.
  String? _repeat;

  bool get _editing => widget.item != null;
  String get _cur => currencyLabel(widget.circle.currency);

  @override
  void initState() {
    super.initState();
    for (final c in [_qty, _unit, _price, _bulk, _title]) {
      c.addListener(_onChanged);
    }
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    for (final c in [_title, _qty, _unit, _price, _place, _note, _bulk]) {
      c.dispose();
    }
    _titleFocus.dispose();
    super.dispose();
  }

  String? _text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  /// Settings shared by every item in a batch.
  Map<String, dynamic> get _common => {
        'item_type': _type,
        'category_id': _categoryId,
        'preferred_place': _text(_place),
        'is_urgent': _urgent,
      };

  Map<String, dynamic>? _currentBody({bool required = true}) {
    final title = _title.text.trim();
    if (title.isEmpty) {
      if (required) throw const ApiError('validation', 'Введите название');
      return null;
    }
    final price = moneyForApi(_price.text);
    return {
      ..._common,
      'title': title,
      'quantity': parseMoney(_qty.text)?.toString(),
      'unit': _text(_unit),
      'price': _perUnit ? null : price,
      'unit_price': _perUnit ? price : null,
      'note': _text(_note),
    };
  }

  String _draftLabel(Map<String, dynamic> b) {
    final parts = <String>[b['title'] as String];
    final q = formatQuantity(b['quantity']);
    if (q.isNotEmpty) parts.add('$q${b['unit'] == null ? '' : ' ${b['unit']}'}');
    final line = _linePrice(b);
    if (line != null) parts.add('${formatMoney(line, compact: true)} $_cur');
    return parts.join(' · ');
  }

  double? _linePrice(Map<String, dynamic> b) {
    final unit = parseMoney(b['unit_price']);
    if (unit != null) return unit * (parseMoney(b['quantity']) ?? 1);
    return parseMoney(b['price']);
  }

  void _applySuggestion(Suggestion s) {
    setState(() {
      _title.text = s.title;
      _title.selection = TextSelection.collapsed(offset: s.title.length);
      _type = s.itemType;
      _qty.text = formatQuantity(s.quantity);
      _unit.text = s.unit ?? '';
      if (s.categoryId != null) _categoryId = s.categoryId;
      if (s.unitPrice != null) {
        _perUnit = true;
        _price.text = formatMoney(s.unitPrice, compact: true);
      } else {
        _perUnit = false;
        _price.text = formatMoney(s.price, compact: true);
      }
      if (_place.text.trim().isEmpty && s.preferredPlace != null) _place.text = s.preferredPlace!;
    });
  }

  List<Suggestion> _matchingSuggestions() {
    final all = ref.watch(suggestionsProvider(widget.circle.id)).valueOrNull ?? const <Suggestion>[];
    final q = _title.text.trim().toLowerCase();
    final drafted = {for (final d in _drafts) (d.body['title'] as String).toLowerCase()};
    bool fresh(Suggestion s) => !drafted.contains(s.title.toLowerCase());
    if (q.isEmpty) return all.where((s) => !s.inList && fresh(s)).take(12).toList();
    return all.where((s) => fresh(s) && s.title.toLowerCase() != q && s.title.toLowerCase().contains(q)).take(8).toList();
  }

  /// «+ Ещё позиция»: keep what's typed as a draft and clear the fields for the next one.
  void _addDraft() {
    try {
      final body = _currentBody()!;
      setState(() {
        _drafts.add(_Draft(body, _draftLabel(body)));
        _repeat = null; // repeating is for a single item
      });
      for (final c in [_title, _qty, _unit, _price, _note]) {
        c.clear();
      }
      _titleFocus.requestFocus();
    } catch (e) {
      showError(e);
    }
  }

  List<Map<String, dynamic>> _collect() {
    if (_listMode) {
      return [
        for (final l in ParsedLine.parse(_bulk.text)) {..._common, 'title': l.title, 'quantity': l.quantity, 'unit': l.unit},
      ];
    }
    final current = _currentBody(required: _drafts.isEmpty);
    return [for (final d in _drafts) d.body, if (current != null) current];
  }

  Future<void> _save() async {
    final repo = ref.read(itemsRepositoryProvider);
    if (_editing) {
      await repo.update(widget.circle.id, widget.item!.id, _currentBody()!);
      invalidateItems(ref, widget.circle.id);
      if (mounted) Navigator.of(context).pop();
      showMessage('Сохранено');
      return;
    }
    final items = [for (final b in _collect()) {...b, 'personal': _personal}];
    if (items.isEmpty) throw const ApiError('validation', 'Впишите хотя бы одну позицию');
    final where = _personal ? 'в ваш список' : 'в общий список';
    if (_repeat != null && items.length == 1) {
      final body = Map<String, dynamic>.of(items.first)..remove('is_urgent');
      await ref.read(familyRepositoryProvider).createRecurring(widget.circle.id, {...body, 'period': _repeat, 'create_now': true});
      invalidateItems(ref, widget.circle.id);
      ref.invalidate(recurringProvider(widget.circle.id));
      if (mounted) Navigator.of(context).pop();
      showMessage('Добавлено $where и будет повторяться ${periodLabel(_repeat!, 1)}');
      return;
    }
    try {
      if (items.length == 1) {
        await repo.create(widget.circle.id, items.first);
      } else {
        await repo.createBatch(widget.circle.id, items);
      }
    } on ApiError catch (e) {
      if (e.code != 'network') rethrow;
      // No internet: keep them on the phone and send when the connection is back.
      await ref.read(pendingItemsProvider.notifier).add(widget.circle.id, items);
      if (mounted) Navigator.of(context).pop();
      showMessage('Нет связи. ${items.length} ${plural(items.length, 'позиция будет отправлена', 'позиции будут отправлены', 'позиций будут отправлены')}, когда появится интернет');
      return;
    }
    invalidateItems(ref, widget.circle.id);
    if (mounted) Navigator.of(context).pop();
    showMessage(items.length == 1 ? 'Добавлено $where' : 'Добавлено ${items.length} ${plural(items.length, 'позиция', 'позиции', 'позиций')} $where');
  }

  int get _pendingCount {
    if (_listMode) return ParsedLine.parse(_bulk.text).length;
    return _drafts.length + (_title.text.trim().isEmpty ? 0 : 1);
  }

  /// «2 л × 12 = 24 смн» / «≈ 12 смн за 1 л».
  String? get _priceHint {
    final p = parseMoney(_price.text);
    final q = parseMoney(_qty.text);
    if (p == null) return null;
    final unit = _text(_unit) ?? 'шт';
    if (_perUnit) {
      final qty = q ?? 1;
      return 'Итого: ${formatQuantity(qty)} $unit × ${formatMoney(p, compact: true)} = ${formatMoney(p * qty, compact: true)} $_cur';
    }
    if (q != null && q > 0 && q != 1) return '≈ ${formatMoney(p / q)} $_cur за 1 $unit';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final categories = ref.watch(categoriesProvider(widget.circle.id)).valueOrNull ?? const <Category>[];
    final shown = categories.where((cat) => cat.itemType == 'both' || cat.itemType == _type).toList();
    final count = _pendingCount;
    final parsed = _listMode ? ParsedLine.parse(_bulk.text) : const <ParsedLine>[];

    final String saveLabel;
    if (_editing) {
      saveLabel = 'Сохранить';
    } else if (count > 1) {
      saveLabel = 'Добавить $count ${plural(count, 'позицию', 'позиции', 'позиций')}';
    } else {
      saveLabel = _personal ? 'Добавить в мой список' : 'Добавить в общий список';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_editing) ...[
          Row(
            children: [
              Expanded(child: _DestCard(title: 'В общий список', sub: 'Купит любой', selected: !_personal, onTap: () => setState(() => _personal = false))),
              const SizedBox(width: 8),
              Expanded(child: _DestCard(title: 'Себе в список', sub: 'Куплю сам', selected: _personal, onTap: () => setState(() => _personal = true))),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'product', label: Text('Товар')),
                  ButtonSegment(value: 'service', label: Text('Услуга')),
                ],
                selected: {_type},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _type = s.first),
              ),
            ),
            if (!_editing) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: 'Вставить сразу несколько — по одной на строку',
                child: FilterChip(
                  avatar: Icon(Icons.format_list_bulleted_rounded, size: 18, color: _listMode ? c.accInk : c.muted),
                  showCheckmark: false,
                  label: const Text('Списком'),
                  selected: _listMode,
                  onSelected: (v) => setState(() {
                    _listMode = v;
                    // Carry over what was already typed so nothing is lost when switching.
                    if (v && _bulk.text.trim().isEmpty) {
                      final lines = [for (final d in _drafts) d.body['title'] as String, if (_title.text.trim().isNotEmpty) _title.text.trim()];
                      if (lines.isNotEmpty) {
                        _bulk.text = '${lines.join('\n')}\n';
                        _drafts.clear();
                        _title.clear();
                      }
                    }
                  }),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        if (_listMode) ...[
          TextField(
            controller: _bulk,
            autofocus: true,
            minLines: 5,
            maxLines: 12,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Каждая позиция с новой строки',
              hintText: 'Молоко 2 л\nХлеб\nЯйца 10\nСыр 0,5 кг',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 8),
          if (parsed.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final l in parsed) Pill(l.label, bg: c.sunk, fg: c.text)],
            )
          else
            Text('Количество в конце строки распознается само: «Молоко 2 л».', style: TextStyle(color: c.muted, fontSize: 12)),
        ] else ...[
          if (_drafts.isNotEmpty) ...[
            for (var i = 0; i < _drafts.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.only(left: 14),
                decoration: BoxDecoration(color: c.accSoft, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  children: [
                    Icon(Icons.check_circle_rounded, size: 18, color: c.acc),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_drafts[i].label, style: TextStyle(color: c.accInk, fontWeight: FontWeight.w700))),
                    IconButton(
                      tooltip: 'Убрать',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _drafts.removeAt(i)),
                      icon: Icon(Icons.close_rounded, size: 18, color: c.accInk),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: _title,
            focusNode: _titleFocus,
            autofocus: !_editing,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: _editing ? TextInputAction.done : TextInputAction.next,
            onSubmitted: _editing ? null : (_) => _title.text.trim().isEmpty ? null : _addDraft(),
            decoration: InputDecoration(
              labelText: _type == 'service' ? 'Что нужно (оплата, ремонт…)' : 'Название',
              suffixIcon: _editing
                  ? null
                  : IconButton(
                      tooltip: 'Ещё позиция',
                      onPressed: _title.text.trim().isEmpty ? null : _addDraft,
                      icon: const Icon(Icons.playlist_add_rounded),
                    ),
            ),
          ),
          if (!_editing) ...[
            Builder(builder: (context) {
              final list = _matchingSuggestions();
              if (list.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final s = list[i];
                      return ActionChip(
                        avatar: Icon(s.inList ? Icons.check_rounded : Icons.history_rounded, size: 16, color: c.muted),
                        label: Text(s.inList ? '${s.title} · уже в списке' : s.title),
                        onPressed: () => _applySuggestion(s),
                      );
                    },
                  ),
                ),
              );
            }),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _qty,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  decoration: const InputDecoration(labelText: 'Кол-во'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: _unit, decoration: const InputDecoration(labelText: 'Ед.', hintText: 'кг, л, шт'))),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  decoration: InputDecoration(
                    labelText: _perUnit ? 'Цена за 1 ${_text(_unit) ?? 'шт'}, $_cur' : 'Сумма за всё, $_cur',
                    hintText: 'необязательно',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SegmentedButton<bool>(
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: const [
                    ButtonSegment(value: true, label: Text('за 1')),
                    ButtonSegment(value: false, label: Text('за всё')),
                  ],
                  selected: {_perUnit},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() => _perUnit = s.first),
                ),
              ),
            ],
          ),
          if (_priceHint != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(_priceHint!, style: TextStyle(color: c.muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
            ),
        ],
        const SizedBox(height: 14),
        Text(
          _listMode || _drafts.isNotEmpty ? 'Категория (для всех)' : 'Категория',
          style: TextStyle(color: c.muted, fontWeight: FontWeight.w700, fontSize: 12.5),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: shown.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final cat = shown[i];
              final colors = categoryColors(cat.icon, Theme.of(context).brightness);
              return ChoicePill(
                label: cat.name,
                dot: colors.fg,
                selected: cat.id == _categoryId,
                onTap: () => setState(() => _categoryId = cat.id == _categoryId ? null : cat.id),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        TextField(controller: _place, decoration: const InputDecoration(labelText: 'Где лучше купить', hintText: 'Необязательно')),
        if (!_listMode) ...[
          const SizedBox(height: 10),
          TextField(controller: _note, decoration: const InputDecoration(labelText: 'Комментарий', hintText: 'Марка, размер…')),
        ],
        if (!_editing && !_listMode && _drafts.isEmpty) ...[
          const SizedBox(height: 12),
          Text('Повторять', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (value, label) in const [(null, 'Один раз'), ('day', 'Каждый день'), ('week', 'Каждую неделю'), ('month', 'Каждый месяц')])
                ChoicePill(label: label, selected: _repeat == value, onTap: () => setState(() => _repeat = value)),
            ],
          ),
          if (_repeat != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                'Позиция появится в списке сейчас, а потом ${periodLabel(_repeat!, 1)} — если прошлая уже куплена.',
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
            ),
        ],
        const SizedBox(height: 10),
        Material(
          color: _urgent ? c.warn : c.sunk,
          borderRadius: BorderRadius.circular(context.shape.cardLike(16)),
          child: SwitchListTile(
            value: _urgent,
            onChanged: (v) => setState(() => _urgent = v),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
            title: const Text('Срочно', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('Все участники получат уведомление', style: TextStyle(color: c.muted, fontSize: 12)),
          ),
        ),
        const SizedBox(height: 16),
        if (!_editing && !_listMode && _repeat == null) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _title.text.trim().isEmpty ? null : _addDraft,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Ещё позиция'),
          ),
          const SizedBox(height: 8),
        ],
        BusyButton(label: saveLabel, onPressed: _save),
      ],
    );
  }
}

class _DestCard extends StatelessWidget {
  const _DestCard({required this.title, required this.sub, required this.selected, required this.onTap});

  final String title;
  final String sub;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: selected ? c.accSoft : c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(context.shape.cardLike(16)),
        side: BorderSide(color: selected ? c.acc : c.line, width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.shape.cardLike(16)),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: selected ? c.accInk : c.text)),
              Text(sub, style: TextStyle(fontSize: 11.5, color: selected ? c.accInk : c.muted, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
