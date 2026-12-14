import 'dart:async';

import 'package:flutter/services.dart';
import 'package:gestia/features/staff/domain/pin_hasher.dart';
import 'package:material_ui/material_ui.dart';

/// Clavier de saisie d'un code PIN : points masqués, pavé numérique tactile
/// et chiffres du clavier physique (PC de caisse).
class PinPad extends StatefulWidget {
  const PinPad({
    required this.onSubmit,
    this.error,
    this.busy = false,
    this.enabled = true,
    super.key,
  });

  /// Appelé avec le PIN saisi (4 à 6 chiffres) sur « Valider » ou Entrée.
  final Future<void> Function(String pin) onSubmit;
  final String? error;
  final bool busy;
  final bool enabled;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  bool get _active => widget.enabled && !widget.busy;

  void _add(String digit) {
    if (!_active || _pin.length >= PinPolicy.maxLength) return;
    setState(() => _pin += digit);
  }

  void _back() {
    if (!_active || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submit() async {
    if (!_active || _pin.length < PinPolicy.minLength) return;
    final pin = _pin;
    setState(() => _pin = '');
    await widget.onSubmit(pin);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final char = event.character;
    if (char != null && RegExp(r'^\d$').hasMatch(char)) {
      _add(char);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      unawaited(_submit());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget key(String digit) => _PadButton(
      key: Key('pin-digit-$digit'),
      onPressed: _active ? () => _add(digit) : null,
      child: Text(digit, style: const TextStyle(fontSize: 24)),
    );
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            label: 'Code PIN, ${_pin.length} chiffres saisis',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < PinPolicy.maxLength; i++)
                  Container(
                    width: 14,
                    height: 14,
                    margin: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length ? scheme.primary : null,
                      border: Border.all(
                        color: i < PinPolicy.minLength || i < _pin.length
                            ? scheme.primary
                            : scheme.outlineVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 40,
            child: Center(
              child: widget.busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      widget.error ?? '',
                      key: const Key('pin-error'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.error),
                    ),
            ),
          ),
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [for (final d in row) key(d)],
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PadButton(
                key: const Key('pin-back'),
                onPressed: _active ? _back : null,
                tooltip: 'Effacer',
                child: const Icon(Icons.backspace_outlined),
              ),
              key('0'),
              _PadButton(
                key: const Key('pin-ok'),
                onPressed: _active && _pin.length >= PinPolicy.minLength
                    ? _submit
                    : null,
                tooltip: 'Valider',
                filled: true,
                child: const Icon(Icons.check),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PadButton extends StatelessWidget {
  const _PadButton({
    required this.onPressed,
    required this.child,
    this.tooltip,
    this.filled = false,
    super.key,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final String? tooltip;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(72, 60)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
    final button = filled
        ? FilledButton(onPressed: onPressed, style: style, child: child)
        : OutlinedButton(onPressed: onPressed, style: style, child: child);
    return Padding(
      padding: const EdgeInsets.all(5),
      child: tooltip == null
          ? button
          : Tooltip(message: tooltip, child: button),
    );
  }
}
