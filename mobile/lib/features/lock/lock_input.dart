import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'app_lock.dart';
import 'pattern_pad.dart';

const pinLength = 4;

/// Asks for a PIN, a password or a pattern; used by the lock screen and by setup.
class LockInput extends StatefulWidget {
  const LockInput({
    super.key,
    required this.kind,
    required this.onSubmit,
    this.title,
    this.error,
    this.enabled = true,
  });

  final LockKind kind;
  final String? title;

  /// Shown under the title (wrong code, «ключи не совпали», a pause).
  final String? error;
  final bool enabled;

  /// The entered secret. Patterns come as «0-4-8-5».
  final Future<void> Function(String secret) onSubmit;

  @override
  State<LockInput> createState() => _LockInputState();
}

class _LockInputState extends State<LockInput> {
  String _pin = '';
  final _password = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  bool _shortPattern = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit(String secret) async {
    if (_busy || !widget.enabled) return;
    setState(() => _busy = true);
    try {
      await widget.onSubmit(secret);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pin = '';
          _password.clear();
        });
      }
    }
  }

  void _press(String key) {
    if (_busy || !widget.enabled) return;
    setState(() {
      if (key == 'del') {
        if (_pin.isNotEmpty) _pin = _pin.substring(0, _pin.length - 1);
      } else if (_pin.length < pinLength) {
        _pin += key;
      }
    });
    if (_pin.length == pinLength) _submit(_pin);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final error = _shortPattern ? 'Соедините хотя бы 4 точки' : widget.error;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.title != null)
          Text(widget.title!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: Center(
            child: Text(
              error ?? '',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.danger, fontWeight: FontWeight.w700, fontSize: 13.5),
            ),
          ),
        ),
        const SizedBox(height: 8),
        switch (widget.kind) {
          LockKind.pin => Column(
              children: [
                Semantics(
                  label: 'Введено ${_pin.length} из $pinLength',
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < pinLength; i++)
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 9),
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < _pin.length ? (widget.error != null ? c.danger : c.acc) : Colors.transparent,
                            border: Border.all(color: i < _pin.length ? Colors.transparent : c.muted, width: 2),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: 300,
                  child: GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 24,
                    childAspectRatio: 1.25,
                    children: [
                      for (final k in const ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', 'del'])
                        if (k.isEmpty)
                          const SizedBox.shrink()
                        else
                          Material(
                            color: k == 'del' ? Colors.transparent : c.card,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => _press(k),
                              child: Center(
                                child: k == 'del'
                                    ? Icon(Icons.backspace_outlined, color: c.text, semanticLabel: 'Стереть')
                                    : Text(k, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ],
            ),
          LockKind.password => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  TextField(
                    controller: _password,
                    autofocus: true,
                    obscureText: _hide,
                    enabled: widget.enabled,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (v) => v.length >= 4 ? _submit(v) : null,
                    decoration: InputDecoration(
                      labelText: 'Пароль',
                      suffixIcon: IconButton(
                        tooltip: _hide ? 'Показать' : 'Скрыть',
                        icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                        onPressed: () => setState(() => _hide = !_hide),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    onPressed: _busy || !widget.enabled ? null : () => _password.text.length >= 4 ? _submit(_password.text) : null,
                    child: _busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Продолжить'),
                  ),
                ],
              ),
            ),
          LockKind.pattern => IgnorePointer(
              ignoring: !widget.enabled || _busy,
              child: PatternPad(
                error: widget.error != null,
                onComplete: (dots) {
                  if (dots.length < 4) {
                    setState(() => _shortPattern = true);
                    return;
                  }
                  setState(() => _shortPattern = false);
                  _submit(dots.join('-'));
                },
              ),
            ),
          LockKind.none => const SizedBox.shrink(),
        },
      ],
    );
  }
}
