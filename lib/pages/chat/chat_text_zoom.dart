import 'package:fluffychat/config/setting_keys.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Pinch with two fingers (or Ctrl + mouse wheel) to change the text size of
/// messages and the chat list. Same setting as Settings > Style > Font size,
/// same range and steps.
class ChatTextZoom extends StatefulWidget {
  /// [locked]: stop the list from scrolling while a zoom gesture is active.
  final Widget Function(BuildContext context, double factor, bool locked)
  builder;

  const ChatTextZoom({super.key, required this.builder});

  static const min = 0.5, max = 2.5;

  /// Bumped on every save so other open zoom areas (chat list next to the
  /// chat on desktop) follow right away.
  static final _saved = ValueNotifier(0);

  /// Rounded to the Settings slider's 0.1 steps.
  static double clampFactor(double f) =>
      (f.clamp(min, max) * 10).roundToDouble() / 10;

  @override
  State<ChatTextZoom> createState() => _ChatTextZoomState();
}

class _ChatTextZoomState extends State<ChatTextZoom> {
  final _pointers = <int, Offset>{};
  double? _startDistance;
  double _startFactor = 1;
  double? _live; // factor while pinching, saved on release
  bool _ctrl = false;

  double get _factor => _live ?? AppSettings.fontSizeFactor.value;

  double get _distance {
    final p = _pointers.values.toList();
    return (p[0] - p[1]).distance;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    ChatTextZoom._saved.addListener(_onSaved);
  }

  void _onSaved() => setState(() {});

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    ChatTextZoom._saved.removeListener(_onSaved);
    super.dispose();
  }

  bool _onKey(KeyEvent _) {
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    if (ctrl != _ctrl) setState(() => _ctrl = ctrl);
    return false;
  }

  void _save(double f) {
    AppSettings.fontSizeFactor.setItem(f);
    _live = null;
    ChatTextZoom._saved.value++;
  }

  void _down(PointerDownEvent e) {
    if (e.kind != PointerDeviceKind.touch) return;
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2) {
      setState(() {
        _startDistance = _distance;
        _startFactor = _factor;
        _live = _factor;
      });
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    final start = _startDistance;
    if (_pointers.length != 2 || start == null || start < 1) return;
    final f = ChatTextZoom.clampFactor(_startFactor * _distance / start);
    if (f != _live) setState(() => _live = f);
  }

  void _up(PointerEvent e) {
    if (_pointers.remove(e.pointer) == null) return;
    if (_startDistance != null && _pointers.length < 2) {
      _startDistance = null;
      final f = _live;
      if (f != null) _save(f);
    }
  }

  void _signal(PointerSignalEvent e) {
    if (e is PointerScrollEvent && _ctrl && e.scrollDelta.dy != 0) {
      _save(
        ChatTextZoom.clampFactor(_factor + (e.scrollDelta.dy < 0 ? 0.1 : -0.1)),
      );
    } else if (e is PointerScaleEvent) {
      _save(ChatTextZoom.clampFactor(_factor * e.scale));
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: _up,
    onPointerSignal: _signal,
    child: widget.builder(context, _factor, _startDistance != null || _ctrl),
  );
}
