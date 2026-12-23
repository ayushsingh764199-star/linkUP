import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/session.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import '../widgets/report.dart';
import 'post_detail_screen.dart';
import 'settings_screen.dart';
import 'users_list_screen.dart';

/// Instagram-style profile. Your own (as a tab) or anyone else's (pushed).
/// Effects: cover parallax while scrolling, avatar zoom-in, follow button morph,
/// count roll, grid tiles pop in.
class ProfileScreen extends StatefulWidget {
  final String? username; // null = me
  final bool isTab;
  const ProfileScreen({super.key, this.username, this.isTab = false});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Map<String, dynamic>? _p;
  List<Map<String, dynamic>>? _posts;
  final _scroll = ScrollController();
  double _offset = 0;
  bool _busy = false;

  String get _username => widget.username ?? (Session.me.value?['username'] as String? ?? '');

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (Motion.s.parallax) setState(() => _offset = _scroll.offset);
    });
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = Map<String, dynamic>.from(await Api.get('/users/$_username') as Map);
      final posts = await Api.get('/users/${p['id']}/posts') as List;
      if (!mounted) return;
      setState(() {
        _p = p;
        _posts = posts.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      });
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _toggleFollow() async {
    final p = _p!;
    setState(() => _busy = true);
    try {
      final r = p['is_following'] == true ? await Api.delete('/users/${p['id']}/follow') : await Api.post('/users/${p['id']}/follow');
      setState(() => _p = Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      backgroundColor: C.bg,
      body: p == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              color: C.blue,
              onRefresh: _load,
              child: CustomScrollView(controller: _scroll, slivers: [
                SliverToBoxAdapter(child: _header(p)),
                SliverToBoxAdapter(child: _tabs()),
                _grid(),
                const SliverToBoxAdapter(child: SizedBox(height: 120)),
              ]),
            ),
    );
  }

  Widget _header(Map<String, dynamic> p) {
    final isMe = p['is_me'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 200,
        child: Stack(clipBehavior: Clip.none, children: [
          // Cover moves at half speed → parallax.
          Positioned(
            left: 0,
            right: 0,
            top: Motion.s.parallax ? _offset * .5 : 0,
            height: 160,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [C.sky, C.wash, C.cloud]),
              ),
              child: const Align(
                alignment: Alignment(1.3, -.2),
                child: Opacity(opacity: .35, child: LinkUpLogo(size: 170, tile: false, animate: false)),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(children: [
                if (!widget.isTab) RoundButton(Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.pop(context)),
                const Spacer(),
                RoundButton(Icons.ios_share_rounded, tooltip: 'Share profile',
                    onTap: () => Share.share('Find me on LinkUp: @${p['username']}')),
                if (!isMe) ...[
                  const SizedBox(width: 8),
                  RoundButton(Icons.more_horiz_rounded, tooltip: 'Report', onTap: () => reportOrBlock(context, 'user', p['id'] as int, p, onBlocked: () {
                        if (mounted) Navigator.pop(context);
                      })),
                ],
                if (isMe) ...[
                  const SizedBox(width: 8),
                  RoundButton(Icons.settings_outlined, tooltip: 'Settings', onTap: () async {
                    await push(context, const SettingsScreen());
                    _load();
                  }),
                ],
              ]),
            ),
          ),
          Positioned(
            left: 20,
            bottom: 0,
            child: PopIn(
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(36), boxShadow: C.soft(.22)),
                child: Avatar(p, size: 92, radius: .36),
              ),
            ),
          ),
        ]),
      ),
      FadeSlideIn(
        delay: Motion.s.d(100),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p['name'] as String, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            Row(children: [
              Text('@${p['username']}', style: TextStyle(color: C.muted, fontWeight: FontWeight.w600)),
              if (p['follows_you'] == true) ...[const SizedBox(width: 8), Chip2(tr('follows you'))],
            ]),
            if ((p['bio'] as String? ?? '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(p['bio'] as String, style: TextStyle(color: C.sub, height: 1.5)),
            ],
          ]),
        ),
      ),
      FadeSlideIn(
        delay: Motion.s.d(200),
        child: Container(
          margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: C.tint, borderRadius: BorderRadius.circular(22)),
          child: Row(children: [
            _stat('posts', p['posts'] as int),
            _stat('followers', p['followers'] as int,
                () => push(context, UsersListScreen(title: 'Followers', path: '/users/${p['id']}/followers'))),
            _stat('following', p['following'] as int,
                () => push(context, UsersListScreen(title: 'Following', path: '/users/${p['id']}/following'))),
            _stat('squads', p['squads'] as int),
          ]),
        ),
      ),
      if (!isMe)
        FadeSlideIn(
          delay: Motion.s.d(300),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Pressable(
              onTap: _busy ? null : _toggleFollow,
              child: AnimatedContainer(
                duration: Motion.s.d(300),
                curve: Curves.easeOutCubic,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p['is_following'] == true ? C.card : C.blue,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: p['is_following'] == true ? C.edge : C.blue, width: 2),
                ),
                child: AnimatedSwitcher(
                  duration: Motion.s.d(250),
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                  child: Text(
                    p['is_following'] == true ? 'Following' : (p['follows_you'] == true ? 'Follow back' : 'Follow'),
                    key: ValueKey(p['is_following']),
                    style: TextStyle(
                        color: p['is_following'] == true ? C.blue : Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
              ),
            ),
          ),
        ),
    ]);
  }

  Widget _stat(String label, int n, [VoidCallback? onTap]) => Expanded(
        child: Pressable(
          onTap: onTap,
          child: Column(children: [
            CountUp(value: n, format: (v) => '${v.round()}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text(label, style: TextStyle(fontSize: 11, color: C.muted, fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  Widget _tabs() => Container(
        margin: const EdgeInsets.only(top: 18),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
        child: Column(children: [
          SizedBox(height: 12, child: Center(child: Icon(Icons.grid_on_rounded, size: 18, color: C.ink))),
          const SizedBox(height: 14),
          Center(child: Container(width: 40, height: 3, decoration: BoxDecoration(color: C.blue, borderRadius: BorderRadius.circular(3)))),
        ]),
      );

  Widget _grid() {
    final posts = _posts ?? [];
    if (posts.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(padding: EdgeInsets.all(40), child: Center(child: Text(tr('No posts yet'), style: TextStyle(color: C.muted)))),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.all(3),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 3, crossAxisSpacing: 3),
        delegate: SliverChildBuilderDelegate(
          (_, i) {
            final post = posts[i];
            final media = post['media'] as List;
            return PopIn(
              delay: Motion.s.stagger(i, 40),
              child: Pressable(
                scale: .96,
                onTap: () async {
                  await push(context, PostDetailScreen(postId: post['id'] as int));
                  _load();
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(fit: StackFit.expand, children: [
                    NetImage(media.isEmpty ? null : (media.first as Map)['thumb'] as String?),
                    if (media.length > 1)
                      const Positioned(top: 6, right: 6, child: Icon(Icons.collections_rounded, color: Colors.white, size: 18)),
                  ]),
                ),
              ),
            );
          },
          childCount: posts.length,
        ),
      ),
    );
  }
}
