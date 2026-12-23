import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/offline.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import '../widgets/report.dart';

/// Full-screen photos: swipe sideways between them, pinch to zoom,
/// swipe down to shrink back into the grid (the Hero animation).
class PhotoViewer extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  final int initial;
  final String heroPrefix;
  final int? planId; // set for photo-dump albums (enables offline save + delete)
  final void Function(int mediaId)? onDelete;
  const PhotoViewer({super.key, required this.items, this.initial = 0, required this.heroPrefix, this.planId, this.onDelete});

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final PageController _page = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  double _drag = 0;

  Map<String, dynamic> get _cur => widget.items[_index];

  Future<void> _download() async {
    if (Offline.supported && widget.planId != null) {
      await Offline.saveOne(widget.planId!, _cur);
      if (mounted) toast(context, 'Saved for offline ✓');
    } else {
      await launchUrl(Uri.parse(Api.media(_cur['url'] as String?)), mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fade = (1 - (_drag.abs() / 400)).clamp(0.0, 1.0);
    return Scaffold(
      backgroundColor: Colors.black.withOpacity(fade),
      body: Stack(children: [
        GestureDetector(
          onVerticalDragUpdate: (d) => setState(() => _drag += d.delta.dy),
          onVerticalDragEnd: (d) {
            if (_drag.abs() > 120 || d.velocity.pixelsPerSecond.dy.abs() > 900) {
              Navigator.pop(context);
            } else {
              setState(() => _drag = 0);
            }
          },
          child: AnimatedContainer(
            duration: _drag == 0 ? Motion.s.d(250) : Duration.zero,
            transform: Matrix4.identity()
              ..translate(0.0, _drag)
              ..scale(1 - (_drag.abs() / 1600)),
            transformAlignment: Alignment.center,
            child: PageView.builder(
              controller: _page,
              itemCount: widget.items.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) {
                final m = widget.items[i];
                final child = m['kind'] == 'video'
                    ? _VideoView(url: Api.media(m['url'] as String?))
                    : InteractiveViewer(
                        maxScale: 4,
                        child: Center(child: NetImage(m['url'] as String?, fit: BoxFit.contain)),
                      );
                return Hero(tag: '${widget.heroPrefix}-$i', child: Material(color: Colors.transparent, child: child));
              },
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Opacity(
              opacity: fade,
              child: Row(children: [
                RoundButton(Icons.close_rounded, tooltip: 'Close', onTap: () => Navigator.pop(context)),
                const Spacer(),
                if (widget.items.length > 1)
                  Chip2('${_index + 1} / ${widget.items.length}', bg: Colors.white24, fg: Colors.white),
                const Spacer(),
                RoundButton(Icons.download_rounded, tooltip: 'Download', onTap: _download),
                if (widget.planId != null && _cur['is_mine'] != true) ...[
                  const SizedBox(width: 8),
                  RoundButton(Icons.flag_outlined, tooltip: 'Report', onTap: () => reportSheet(context, 'photo', _cur['id'] as int)),
                ],
                if (widget.onDelete != null && _cur['is_mine'] == true) ...[
                  const SizedBox(width: 8),
                  RoundButton(Icons.delete_outline_rounded, tooltip: 'Delete', onTap: () {
                    widget.onDelete!(_cur['id'] as int);
                    Navigator.pop(context);
                  }),
                ],
              ]),
            ),
          ),
        ),
        if (_cur['uploader'] != null)
          Positioned(
            left: 16,
            bottom: 24,
            child: Opacity(
              opacity: fade,
              child: Row(children: [
                Avatar(Map<String, dynamic>.from(_cur['uploader'] as Map), size: 30),
                const SizedBox(width: 8),
                Text('${(_cur['uploader'] as Map)['name']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _VideoView extends StatefulWidget {
  final String url;
  const _VideoView({required this.url});
  @override
  State<_VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<_VideoView> {
  VideoPlayerController? _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    try {
      _c = VideoPlayerController.networkUrl(Uri.parse(widget.url))
        ..setLooping(true)
        ..initialize().then((_) {
          if (mounted) setState(() {});
          _c?.play();
        }).catchError((_) {
          if (mounted) setState(() => _failed = true);
        });
    } catch (_) {
      _failed = true; // e.g. Windows desktop has no built-in video player plugin
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Center(
        child: PillButton('Open video', icon: Icons.play_arrow_rounded,
            onTap: () => launchUrl(Uri.parse(widget.url), mode: LaunchMode.externalApplication)),
      );
    }
    final c = _c;
    if (c == null || !c.value.isInitialized) return const Center(child: CircularProgressIndicator(color: Colors.white));
    return GestureDetector(
      onTap: () {
        c.value.isPlaying ? c.pause() : c.play();
        setState(() {});
      },
      child: Center(
        child: AspectRatio(
          aspectRatio: c.value.aspectRatio,
          child: Stack(alignment: Alignment.center, children: [
            RepaintBoundary(child: VideoPlayer(c)),
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: c,
              builder: (_, v, __) => v.isBuffering
                  ? const CircularProgressIndicator(color: Colors.white)
                  : v.isPlaying
                      ? const SizedBox.shrink()
                      : const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 64),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: VideoProgressIndicator(c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Colors.white38, backgroundColor: Colors.white12)),
            ),
          ]),
        ),
      ),
    );
  }
}
