import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../core/api.dart';
import '../core/device.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';

bool isVideo(String? path) => path != null && RegExp(r'\.(mp4|mov|webm)$').hasMatch(path);

/// A video that plays by itself, muted and looping, while at least 60% of it is on screen.
/// Kept smooth by: unloading it off screen (it continues where it was), pausing it under other
/// screens, playing only one feed video at a time, and drawing it on its own layer so the post
/// around it isn't redrawn for every video frame.
/// [still] shows just the first frame (story row, profile grid).
class AutoVideo extends StatefulWidget {
  final String path;
  final bool soundButton;
  final bool still;
  const AutoVideo(this.path, {super.key, this.soundButton = false, this.still = false});
  @override
  State<AutoVideo> createState() => _AutoVideoState();
}

class _AutoVideoState extends State<AutoVideo> {
  static final _open = <String, int>{}; // loaded players per kind
  static final _left = <String, Duration>{}; // where each video was when it scrolled away
  static bool _muted = true; // one choice for the whole feed, like other apps
  final _id = UniqueKey();
  VideoPlayerController? _c;
  bool _ready = false, _onScreen = false, _onTop = true, _counted = false;

  // Each kind has its own places, so thumbnails can't stop the feed's video from loading.
  String get _kind => widget.still ? 'still' : (widget.soundButton ? 'feed' : 'grid');
  int get _places {
    final light = Device.power == Power.light;
    return widget.still ? (light ? 2 : 6) : (widget.soundButton || light ? 1 : 2);
  }

  @override
  void initState() {
    super.initState();
    Motion.spec.addListener(_playOrPause); // battery saver turned on, phone got hot…
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onTop = ModalRoute.isCurrentOf(context) ?? true;
    _playOrPause();
  }

  Future<void> _load() async {
    if (_c != null || (_open[_kind] ?? 0) >= _places || !(widget.still || Motion.autoplay)) return;
    _open[_kind] = (_open[_kind] ?? 0) + 1;
    final c = _c = VideoPlayerController.networkUrl(Uri.parse(Api.media(widget.path)),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true)); // don't stop the user's music
    try {
      await c.initialize();
      if (_c != c) return; // scrolled away meanwhile
      await c.setVolume(_muted || widget.still ? 0 : 1);
      if (!widget.still) {
        await c.setLooping(true);
        final at = _left.remove(widget.path);
        if (at != null && at < c.value.duration) await c.seekTo(at);
      }
      if (!mounted || _c != c) return;
      setState(() => _ready = true);
      _playOrPause();
    } catch (_) {
      if (_c == c) _unload(); // can't play here: the play icon stays, tapping opens the viewer
    }
  }

  void _playOrPause() {
    final c = _c;
    if (c == null || !_ready || widget.still) return;
    final play = _onScreen && _onTop && Motion.autoplay;
    play ? c.play() : c.pause();
    _count(play);
  }

  void _count(bool playing) {
    if (_counted == playing) return;
    _counted = playing;
    final n = Motion.videosPlaying.value + (playing ? 1 : -1);
    // After this frame: other widgets listen, and we may be in the middle of building.
    WidgetsBinding.instance.addPostFrameCallback((_) => Motion.videosPlaying.value = n < 0 ? 0 : n);
  }

  void _unload() {
    final c = _c;
    if (c == null) return;
    if (_ready && !widget.still) {
      if (_left.length > 50) _left.clear();
      _left[widget.path] = c.value.position;
    }
    _c = null;
    _ready = false;
    _open[_kind] = (_open[_kind] ?? 1) - 1;
    _count(false);
    c.dispose();
  }

  @override
  void dispose() {
    Motion.spec.removeListener(_playOrPause);
    _unload();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return VisibilityDetector(
      key: _id,
      onVisibilityChanged: (v) {
        if (!mounted) return;
        _onScreen = v.visibleFraction > .6;
        if (_onScreen) {
          _load();
          _playOrPause();
        } else if (v.visibleFraction < .3) {
          setState(_unload);
        }
      },
      child: ColoredBox(
        color: C.night,
        child: Stack(fit: StackFit.expand, children: [
          if (c == null || !_ready) const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 44)),
          if (c != null && _ready)
            RepaintBoundary(
              child: FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
              ),
            ),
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
