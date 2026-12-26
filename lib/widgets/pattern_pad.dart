import 'package:fluffychat/l10n/l10n.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// LJ fork: nine dots to draw an unlock pattern on. A finished pattern is the
/// dots in order, 1 (top left) to 9 (bottom right), like "14789".
class PatternPad extends StatefulWidget {
  final void Function(String pattern) onDone;
  final bool enabled;

  const PatternPad({required this.onDone, this.enabled = true, super.key});

  @override
  State<PatternPad> createState() => _PatternPadState();
}

class _PatternPadState extends State<PatternPad> {
  static const _size = 264.0;
  static const _cell = _size / 3;
  final _dots = <int>[];
  Offset? _finger;

  static Offset _center(int dot) =>
      Offset((dot % 3 + 0.5) * _cell, (dot ~/ 3 + 0.5) * _cell);

  void _touch(Offset at) {
    if (!widget.enabled) return;
    setState(() {
      _finger = at;
      for (var dot = 0; dot < 9; dot++) {
        if (_dots.contains(dot) ||
            (_center(dot) - at).distance > _cell * 0.35) {
          continue;
        }
        // A straight line over an unused dot takes that one too, as on Android.
        if (_dots.lastOrNull case final last?) {
          final middle = (last + dot) ~/ 2;
          if ((_center(last) + _center(dot)) / 2 == _center(middle) &&
              !_dots.contains(middle)) {
            _dots.add(middle);
          }
        }
        _dots.add(dot);
      }
    });
  }

  void _lift({bool cancelled = false}) {
    final pattern = _dots.map((dot) => dot + 1).join();
    setState(() {
      _dots.clear();
      _finger = null;
    });
    if (!cancelled && pattern.isNotEmpty) widget.onDone(pattern);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Pattern of nine dots',
      // Claims the finger at once, or a list around it scrolls instead.
      child: RawGestureDetector(
        gestures: {
          EagerGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                EagerGestureRecognizer.new,
                (_) {},
              ),
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _touch(e.localPosition),
          onPointerMove: (e) => _touch(e.localPosition),
          onPointerUp: (_) => _lift(),
          onPointerCancel: (_) => _lift(cancelled: true),
          child: CustomPaint(
            size: const Size.square(_size),
            painter: _PatternPainter(
              [for (final dot in _dots) _center(dot)],
              _finger,
              widget.enabled ? colors.primary : colors.outlineVariant,
              colors.outline,
            ),
          ),
        ),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  final List<Offset> used;
  final Offset? finger;
  final Color active, idle;

  _PatternPainter(this.used, this.finger, this.active, this.idle);

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = active
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    final points = [...used, if (used.isNotEmpty) ?finger];
    for (var i = 1; i < points.length; i++) {
      canvas.drawLine(points[i - 1], points[i], line);
    }
    for (var dot = 0; dot < 9; dot++) {
      final center = _PatternPadState._center(dot);
      final isUsed = used.contains(center);
      canvas.drawCircle(
        center,
        isUsed ? 14 : 8,
        Paint()..color = isUsed ? active : idle,
      );
    }
  }

  @override
  bool shouldRepaint(_PatternPainter old) => true;
}

/// Asks for a new pattern, drawn twice; null if cancelled.
Future<String?> showNewPatternDialog(BuildContext context) =>
    showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (_) => const _NewPatternDialog(),
    );

class _NewPatternDialog extends StatefulWidget {
  const _NewPatternDialog();

  @override
  State<_NewPatternDialog> createState() => _NewPatternDialogState();
}

class _NewPatternDialogState extends State<_NewPatternDialog> {
  String? _first;
  String _hint = 'Connect at least 4 dots.';

  void _drawn(String pattern) {
    if (pattern.length < 4) {
      setState(() => _hint = 'Too short: connect at least 4 dots.');
    } else if (_first == null) {
      setState(() {
        _first = pattern;
        _hint = 'Draw it once more to confirm.';
      });
    } else if (_first == pattern) {
      Navigator.of(context).pop(pattern);
    } else {
      setState(() {
        _first = null;
        _hint = "That didn't match. Draw a new pattern.";
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Choose a pattern'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(_hint),
        const SizedBox(height: 16),
        PatternPad(onDone: _drawn),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(L10n.of(context).cancel),
      ),
    ],
  );
}
