import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../screens/comments_sheet.dart';
import '../screens/photo_viewer.dart';
import '../screens/profile_screen.dart';
import 'auto_video.dart';
import 'common.dart';
import 'report.dart';

/// A feed post: header, fanned photo stack (like the design), caption, like/comment pills.
/// Double-tap the photo to like it — big heart + particles.
class PostCard extends StatefulWidget {
  final Map<String, dynamic> post;
  final VoidCallback? onDeleted;
  const PostCard({super.key, required this.post, this.onDeleted});

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> with SingleTickerProviderStateMixin {
  late Map<String, dynamic> p = widget.post;
  final _heart = GlobalKey<BigHeartState>();
  final _burst = GlobalKey<BurstState>();
  late final AnimationController _fan = AnimationController(vsync: this, duration: Motion.s.d(900));
  bool _beat = false;

  @override
  void initState() {
    super.initState();
    if (_fan.duration == Duration.zero) {
      _fan.value = 1;
    } else {
      Future.delayed(Motion.s.d(350), () {
        if (mounted) _fan.forward();
      });
    }
  }

  @override
  void didUpdateWidget(PostCard old) {
    super.didUpdateWidget(old);
    if (old.post != widget.post) p = widget.post;
  }

  @override
  void dispose() {
    _fan.dispose();
    super.dispose();
  }

  Future<void> _toggleLike({bool onlyLike = false}) async {
    final liked = p['liked'] == true;
    if (onlyLike && liked) return;
    // Optimistic update: change the screen first, then tell the server.
    setState(() {
      p = {...p, 'liked': !liked, 'likes': (p['likes'] as int) + (liked ? -1 : 1)};
      _beat = !liked;
    });
    if (!liked) {
      Motion.tick();
      _burst.currentState?.fire();
    }
    try {
      final r = liked ? await Api.delete('/posts/${p['id']}/like') : await Api.post('/posts/${p['id']}/like');
      if (mounted) setState(() => p = Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (mounted) {
        setState(() => p = {...p, 'liked': liked, 'likes': (p['likes'] as int) + (liked ? 1 : -1)});
        toast(context, e);
      }
    }
  }

  void _doubleTap() {
    _heart.currentState?.show();
    _toggleLike(onlyLike: true);
  }

  Future<void> _openComments() async {
    final count = await showCommentsSheet(context, p['id'] as int);
    if (count != null && mounted) setState(() => p = {...p, 'comments': count});
  }

  Future<void> _menu() async {
    final del = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.delete_outline_rounded, color: C.heart),
          title: Text(tr('Delete post'), style: TextStyle(color: C.heart, fontWeight: FontWeight.w700)),
          onTap: () => Navigator.pop(ctx, true),
        ),
      ),
    );
    if (del != true || !mounted) return;
    if (!await confirm(context, 'Delete this post?', "This can't be undone.", yes: 'Delete', danger: true)) return;
    try {
      await Api.delete('/posts/${p['id']}');
      widget.onDeleted?.call();
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final author = Map<String, dynamic>.from(p['author'] as Map);
    final media = (p['media'] as List).cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: C.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Pressable(
            onTap: () => push(context, ProfileScreen(username: author['username'] as String)),
            child: Avatar(author, size: 42),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(author['name'] as String, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              Text('@${author['username']} · ${timeAgo(p['created_at'])}', style: TextStyle(fontSize: 12, color: C.muted)),
            ]),
          ),
          RoundButton(Icons.more_horiz_rounded, tooltip: 'Post options', size: 38,
              onTap: p['is_mine'] == true ? _menu : () => reportOrBlock(context, 'post', p['id'] as int, author, onBlocked: widget.onDeleted)),
        ]),
        const SizedBox(height: 14),
        GestureDetector(
          onDoubleTap: _doubleTap,
          onTap: () => Navigator.of(context).push(fadeRoute(PhotoViewer(items: media, heroPrefix: 'post${p['id']}'))),
          child: Burst(
            key: _burst,
            style: BurstStyle.hearts,
            child: Stack(alignment: Alignment.center, children: [
              const SizedBox(width: double.infinity),
              _Fan(media: media, fan: _fan, heroPrefix: 'post${p['id']}'),
              BigHeart(key: _heart),
            ]),
          ),
        ),
        if ((p['caption'] as String).isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(p['caption'] as String, style: TextStyle(fontSize: 14, height: 1.5, color: C.sub)),
        ],
        const SizedBox(height: 12),
        Row(children: [
          _ActionPill(
            onTap: _toggleLike,
            child: Row(children: [
              AnimatedScale(
                scale: _beat ? 1.0 : 1.0,
                duration: Motion.s.d(300),
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(p['liked']),
                  tween: Tween(begin: p['liked'] == true ? 1.5 : 1.0, end: 1.0),
                  duration: Motion.s.d(450),
                  curve: Motion.s.springy ? Curves.elasticOut : Curves.easeOut,
                  builder: (_, s, child) => Transform.scale(scale: s, child: child),
                  child: Icon(p['liked'] == true ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                      size: 19, color: p['liked'] == true ? C.heart : C.ink),
                ),
              ),
              const SizedBox(width: 6),
              AnimatedSwitcher(
                duration: Motion.s.d(250),
                transitionBuilder: (c, a) => SlideTransition(
                    position: Tween(begin: const Offset(0, .6), end: Offset.zero).animate(a), child: FadeTransition(opacity: a, child: c)),
                child: Text('${p['likes']}', key: ValueKey(p['likes']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              ),
            ]),
          ),
          const SizedBox(width: 8),
          _ActionPill(
            onTap: _openComments,
            child: Row(children: [
              const Icon(Icons.mode_comment_outlined, size: 18),
              const SizedBox(width: 6),
              Text('${p['comments']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            ]),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Pressable(
              onTap: _openComments,
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(99)),
                child: Row(children: [
                  Icon(Icons.sentiment_satisfied_alt_rounded, size: 16, color: C.muted),
                  SizedBox(width: 6),
                  Text(tr('Comment…'), style: TextStyle(fontSize: 12, color: C.muted)),
                ]),
              ),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _ActionPill extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  const _ActionPill({required this.child, required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: C.line)),
          child: child,
        ),
      );
}

/// One photo = big rounded image. Two or more = the fanned stack from the design,
/// which opens out like playing cards when the post appears.
class _Fan extends StatelessWidget {
  final List<Map<String, dynamic>> media;
  final AnimationController fan;
  final String heroPrefix;
  const _Fan({required this.media, required this.fan, required this.heroPrefix});

  Widget _tile(Map<String, dynamic> m, {double radius = 15, bool hero = false, int i = 0}) {
    Widget img = Stack(fit: StackFit.expand, children: [
      if (m['kind'] == 'video' && hero)
        AutoVideo('${m['url']}', soundButton: true)
      else if (m['kind'] == 'video')
        // Behind the front photo in a stack: a still tile, so only one video runs per post.
        const ColoredBox(color: Color(0xFF26282F), child: Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 40)))
      else
        NetImage(m['thumb'] as String?),
    ]);
    if (hero) img = Hero(tag: '$heroPrefix-$i', child: img);
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: img);
  }

  @override
  Widget build(BuildContext context) {
    if (media.length == 1) {
      // Never taller than most of the screen, so it also fits sideways phones and short ones.
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .72),
          child: AspectRatio(aspectRatio: 4 / 5, child: _tile(media.first, hero: true, radius: 18)),
        ),
      );
    }
    return SizedBox(
      height: 330,
      width: double.infinity,
      child: AnimatedBuilder(
        animation: fan,
        builder: (_, __) {
          final t = Motion.s.springy ? Curves.easeOutBack.transform(fan.value) : Curves.easeOut.transform(fan.value);
          return Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
            if (media.length > 2)
              Transform.translate(
                offset: Offset(46 * t, 8),
                child: Transform.rotate(angle: .13 * t, child: _shadowed(SizedBox(width: 230, height: 280, child: _tile(media[2])))),
              ),
            Transform.translate(
              offset: Offset(-46 * t, 8),
              child: Transform.rotate(angle: -.14 * t, child: _shadowed(SizedBox(width: 230, height: 280, child: _tile(media[1])))),
            ),
            _shadowed(Container(
              width: 256,
              height: 312,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18)),
              child: _tile(media.first, hero: true),
            )),
            Positioned(
              right: 0,
              bottom: 0,
              child: Chip2('${media.length}', icon: Icons.collections_rounded, bg: C.night, fg: Colors.white),
            ),
          ]);
        },
      ),
    );
  }

  Widget _shadowed(Widget child) => DecoratedBox(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(.16), blurRadius: 24, offset: const Offset(0, 12)),
        ]),
        child: child,
      );
}
