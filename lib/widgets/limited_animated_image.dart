import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// LJ fork: shows image bytes like Image.memory, but an animated image
/// (GIF/WebP/APNG) plays for [playFor] plus the rest of the loop it is in, then
/// freezes with a play button that runs it again. Still images render as usual.
class LimitedAnimatedImage extends StatefulWidget {
  static const playFor = Duration(seconds: 10);

  /// Whether to freeze after the [shown]th frame: only on a loop's last frame.
  @visibleForTesting
  static bool shouldStop(int shown, int frameCount, Duration played) =>
      shown % frameCount == 0 && (frameCount == 1 || played >= playFor);

  final Uint8List bytes;
  final double? width;
  final double? height;
  final BoxFit? fit;
  final FilterQuality filterQuality;
  final ImageErrorWidgetBuilder? errorBuilder;

  const LimitedAnimatedImage(
    this.bytes, {
    this.width,
    this.height,
    this.fit,
    this.filterQuality = FilterQuality.medium,
    this.errorBuilder,
    super.key,
  });

  @override
  State<LimitedAnimatedImage> createState() => _LimitedAnimatedImageState();
}

class _LimitedAnimatedImageState extends State<LimitedAnimatedImage> {
  ui.Image? _frame;
  bool _animated = false;
  bool _playing = false;
  Object? _error;
  int _run = 0; // bumps on every play; stale loops stop themselves

  @override
  void initState() {
    super.initState();
    _play();
  }

  @override
  void didUpdateWidget(LimitedAnimatedImage old) {
    super.didUpdateWidget(old);
    if (!identical(old.bytes, widget.bytes)) _play();
  }

  Future<void> _play() async {
    final run = ++_run;
    final ui.Codec codec;
    try {
      codec = await ui.instantiateImageCodec(widget.bytes);
    } catch (e) {
      if (mounted) setState(() => _error = e);
      return;
    }
    _animated = codec.frameCount > 1;
    if (mounted) setState(() => _playing = _animated);
    final played = Stopwatch()..start();
    var shown = 0;
    try {
      while (mounted && run == _run) {
        final info = await codec.getNextFrame();
        if (!mounted || run != _run) {
          info.image.dispose();
          break;
        }
        setState(() {
          _frame?.dispose();
          _frame = info.image;
        });
        if (LimitedAnimatedImage.shouldStop(
          ++shown,
          codec.frameCount,
          played.elapsed,
        )) {
          break;
        }
        await Future.delayed(
          info.duration > Duration.zero
              ? info.duration
              : const Duration(milliseconds: 100),
        );
      }
    } finally {
      codec.dispose();
    }
    if (mounted && run == _run) setState(() => _playing = false);
  }

  @override
  void dispose() {
    _run++;
    _frame?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      return widget.errorBuilder?.call(context, error, null) ??
          const SizedBox.shrink();
    }
    final image = RawImage(
      image: _frame,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      filterQuality: widget.filterQuality,
    );
    if (!_animated || _playing) return image;
    return Stack(
      alignment: Alignment.center,
      children: [
        image,
        Material(
          color: Colors.black54,
          shape: const CircleBorder(),
          child: IconButton(
            tooltip: 'Play',
            color: Colors.white,
            icon: const Icon(Icons.play_arrow),
            onPressed: _play,
          ),
        ),
      ],
    );
  }
}
