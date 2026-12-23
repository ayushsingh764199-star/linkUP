import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../core/api.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';

bool isVideo(String? path) => path != null && RegExp(r'\.(mp4|mov|webm)$').hasMatch(path);

/// A video that plays by itself, muted and looping, while at least 60% of it is on screen.
/// Off screen it is unloaded completely, and at most two play at once, so scrolling stays smooth.
/// On slow phones or with "Reduce effects" it waits for a tap instead.
class AutoVideo extends StatefulWidget {
  final String path;
  final bool soundButton;
  const AutoVideo(this.path, {super.key, this.soundButton = false});
  @override
  State<AutoVideo> createState() => _AutoVideoState();
}

class _AutoVideoState extends State<AutoVideo> {
  static int _playing = 0;
  static bool _muted = true; // one choice for the whole feed, like other apps
  final _id = UniqueKey();
  VideoPlayerController? _c;
  bool _ready = false;

  Future<void> _start() async {
    if (_c != null || _playing >= 2 || !Motion.s.parallax) return;
    _playing++;
    final c = _c = VideoPlayerController.networkUrl(Uri.parse(Api.media(widget.path)),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true)); // don't stop the user's music
    try {
      await c.initialize();
      if (_c != c) return; // scrolled away meanwhile
      await c.setLooping(true);
      await c.setVolume(_muted ? 0 : 1);
      await c.play();
      if (mounted && _c == c) setState(() => _ready = true);
    } catch (_) {
      if (_c == c) _stop(); // can't play here: the play icon stays, tapping opens the viewer
    }
  }

  void _stop() {
    final c = _c;
    if (c == null) return;
    _c = null;
    _playing--;
    if (mounted) setState(() => _ready = false);
    c.dispose();
  }

  @override
  void dispose() {
    final c = _c;
    if (c != null) {
      _c = null;
      _playing--;
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return VisibilityDetector(
      key: _id,
      onVisibilityChanged: (v) {
        if (!mounted) return;
        if (v.visibleFraction > .6) {
          _start();
        } else if (v.visibleFraction < .3) {
          _stop();
        }
      },
      child: ColoredBox(
        color: C.night,
        child: Stack(fit: StackFit.expand, children: [
          if (c != null && _ready)
            FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
            )
          else
            const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 44)),
          if (widget.soundButton && _ready)
            Positioned(
              left: 10,
              bottom: 10,
              child: Semantics(
                button: true,
                label: _muted ? 'Turn sound on' : 'Turn sound off',
                child: Pressable(
                  onTap: () {
                    setState(() => _muted = !_muted);
                    _c?.setVolume(_muted ? 0 : 1);
                  },
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(13)),
                    child: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white, size: 20),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
