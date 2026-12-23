import 'dart:async';
import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api.dart';
import '../core/live.dart';
import '../core/offline.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import 'photo_viewer.dart';
import 'recap_screen.dart';

/// Shared album for a plan. Photos drop into a masonry grid; tap one to zoom it full screen.
/// "Offline" saves the whole album on the phone; with no internet it shows the saved copy.
class DumpScreen extends StatefulWidget {
  final Map<String, dynamic> plan;
  const DumpScreen({super.key, required this.plan});
  @override
  State<DumpScreen> createState() => _DumpScreenState();
}

class _DumpScreenState extends State<DumpScreen> {
  List<Map<String, dynamic>>? _items;
  List<File> _offline = [];
  bool _isOffline = false;
  bool _uploading = false;
  String? _saving; // "12 / 40"
  StreamSubscription? _sub;

  int get _planId => widget.plan['id'] as int;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = Live.events.where((e) => e['type'] == 'dump_updated' && e['plan_id'] == _planId).listen((_) => _load());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Api.get('/plans/$_planId/media') as List;
      if (mounted) {
        setState(() {
          _items = r.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          _isOffline = false;
        });
      }
    } on ApiException catch (e) {
      if (e.status == 0) {
        final files = await Offline.album(_planId);
        if (mounted) {
          setState(() {
            _offline = files;
            _isOffline = true;
            _items ??= [];
          });
        }
      } else if (mounted) {
        toast(context, e);
      }
    }
  }

  Future<void> _add() async {
    final picked = await ImagePicker().pickMultiImage(maxWidth: 2400, imageQuality: 90, limit: 30);
    if (picked.isEmpty) return;
    await _upload(picked);
  }

  Future<void> _addVideo() async {
    final v = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (v != null) await _upload([v]);
  }

  Future<void> _upload(List<XFile> files) async {
    setState(() => _uploading = true);
    try {
      await Api.upload('/plans/$_planId/media', files);
      await _load();
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _saveOffline() async {
    final items = _items ?? [];
    if (!Offline.supported) {
      toast(context, 'Saving albums offline works in the phone and desktop apps');
      return;
    }
    if (items.isEmpty) return;
    setState(() => _saving = '0 / ${items.length}');
    try {
      await Offline.saveAlbum(_planId, items, (d, t) {
        if (mounted) setState(() => _saving = '$d / $t');
      });
      if (mounted) toast(context, 'Album saved — it opens without internet now ✓');
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  Future<void> _delete(int id) async {
    try {
      await Api.delete('/media/$id');
      _load();
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final people = {for (final m in items ?? const <Map<String, dynamic>>[]) (m['uploader'] as Map)['id']}.length;
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Row(children: [
                RoundButton(Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.pop(context)),
                const Spacer(),
                Pressable(
                  onTap: _saving == null ? _saveOffline : null,
                  child: Chip2(_saving == null ? 'Offline' : 'Saving $_saving', icon: Icons.download_rounded),
                ),
              ]),
            ),
          ),
          SliverToBoxAdapter(
            child: FadeSlideIn(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${widget.plan['title']} dump 📸', style: const TextStyle(fontFamily: 'Display', fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -1)),
                  const SizedBox(height: 4),
                  Text(
                    _isOffline
                        ? 'No internet — showing ${_offline.length} saved photos'
                        : '${items?.length ?? 0} photos & videos · from $people ${people == 1 ? 'person' : 'people'}',
                    style: TextStyle(color: _isOffline ? C.spark : C.muted, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 14),
                  Row(children: [
                    PillButton('Play recap', dark: true, icon: Icons.play_arrow_rounded,
                        onTap: (items?.where((m) => m['kind'] == 'photo').length ?? 0) < 2
                            ? null
                            : () => Navigator.of(context).push(fadeRoute(RecapScreen(plan: widget.plan, items: items!)))),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Pressable(
                        onLongPress: _addVideo,
                        child: PillButton(_uploading ? 'Uploading…' : '+ Add photos', busy: _uploading, onTap: _add),
                      ),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
          if (items == null)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              sliver: SliverMasonryGrid.count(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childCount: 6,
                itemBuilder: (_, i) => Shimmer(height: [220.0, 160.0, 180.0, 240.0, 200.0, 170.0][i]),
              ),
            )
          else if (_isOffline)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              sliver: SliverMasonryGrid.count(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childCount: _offline.length,
                itemBuilder: (_, i) => ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.file(_offline[i], fit: BoxFit.cover)),
              ),
            )
          else if (items.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(title: 'Nothing here yet', body: 'Be the first to drop photos from this plan.'),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 40),
              sliver: SliverMasonryGrid.count(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childCount: items.length,
                itemBuilder: (_, i) {
                  final m = items[i];
                  final w = (m['width'] as int? ?? 0), h = (m['height'] as int? ?? 0);
                  final ratio = (w > 0 && h > 0) ? (w / h).clamp(.6, 1.4) : (i % 3 == 0 ? .75 : 1.0);
                  return _DropIn(
                    key: ValueKey(m['id']),
                    delay: Motion.s.stagger(i, 60),
                    child: Pressable(
                      scale: .96,
                      onTap: () => Navigator.of(context).push(fadeRoute(PhotoViewer(
                          items: items, initial: i, heroPrefix: 'dump$_planId', planId: _planId, onDelete: _delete))),
                      child: AspectRatio(
                        aspectRatio: ratio.toDouble(),
                        child: Hero(
                          tag: 'dump$_planId-$i',
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: Stack(fit: StackFit.expand, children: [
                              NetImage(m['thumb'] as String?),
                              if (m['kind'] == 'video')
                                const Center(child: CircleAvatar(backgroundColor: Colors.black45, child: Icon(Icons.play_arrow_rounded, color: Colors.white))),
                              Positioned(left: 8, bottom: 8, child: Avatar(Map<String, dynamic>.from(m['uploader'] as Map), size: 26)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ]),
      ),
    );
  }
}

/// Photos fall into place with a little tilt — the photo-dump entrance.
class _DropIn extends StatelessWidget {
  final Widget child;
  final Duration delay;
  const _DropIn({super.key, required this.child, required this.delay});

  @override
  Widget build(BuildContext context) {
    if (!Motion.s.springy) return FadeSlideIn(delay: delay, from: const Offset(0, -20), child: child);
    return FadeSlideIn(
      delay: delay,
      from: const Offset(0, -34),
      ms: 650,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: -.05, end: 0),
        duration: Motion.s.d(800) + delay,
        curve: Curves.elasticOut,
        builder: (_, a, c) => Transform.rotate(angle: a, child: c),
        child: child,
      ),
    );
  }
}
