import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/live.dart';
import '../core/session.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/extras.dart';
import '../motion/motion.dart';
import '../motion/scenes.dart';
import '../widgets/auto_video.dart';
import '../widgets/common.dart';
import '../widgets/post_card.dart';
import 'create_post_screen.dart';
import 'discover_screen.dart';
import 'dump_screen.dart';
import 'notifications_screen.dart';
import 'plan_screen.dart';
import 'profile_screen.dart';
import 'search_screen.dart';
import 'users_list_screen.dart';

/// Home: menu · title · bell · search, the stories row, upcoming plans, then the feed.
/// Motion: stories pop in one by one, cards rise with a stagger, the feed loads more as you scroll.
class HomeScreen extends StatefulWidget {
  final VoidCallback onOpenSquads;
  const HomeScreen({super.key, required this.onOpenSquads});
  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>>? _feed;
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _suggested = [];
  List<Map<String, dynamic>> _memories = [];
  bool _loadingMore = false, _end = false;
  String? _error;
  final _scroll = ScrollController();
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    refresh();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) _more();
    });
    _sub = Live.events.where((e) => e['type'] == 'plan_updated').listen((_) => _loadPlans());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _sub?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    try {
      final feed = await Api.get('/feed') as List;
      await _loadPlans();
      _loadMemories();
      if (feed.isEmpty) {
        final s = await Api.get('/users/suggested') as List;
        _suggested = s.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
      if (!mounted) return;
      setState(() {
        _feed = feed.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _end = feed.length < 15;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _loadPlans() async {
    try {
      final p = await Api.get('/plans/upcoming') as List;
      if (mounted) setState(() => _plans = p.map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (_) {}
  }

  Future<void> _loadMemories() async {
    try {
      final r = await Api.get('/memories') as List;
      if (mounted) setState(() => _memories = r.map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (_) {}
  }

  Future<void> _more() async {
    final feed = _feed;
    if (_loadingMore || _end || feed == null || feed.isEmpty) return;
    _loadingMore = true;
    try {
      final r = await Api.get('/feed', {'before_id': feed.last['id']}) as List;
      if (mounted) {
        setState(() {
          feed.addAll(r.map((e) => Map<String, dynamic>.from(e as Map)));
          _end = r.length < 15;
        });
      }
    } catch (_) {
    } finally {
      _loadingMore = false;
    }
  }

  Future<void> newPost() async {
    final posted = await push<bool>(context, const CreatePostScreen());
    if (posted == true) {
      refresh();
      if (_scroll.hasClients) _scroll.animateTo(0, duration: Motion.s.d(500), curve: Curves.easeOutCubic);
    }
  }

  void _menu() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.groups_rounded), title: Text(tr('My squads')), onTap: () {
            Navigator.pop(ctx);
            widget.onOpenSquads();
          }),
          ListTile(leading: const Icon(Icons.person_search_rounded), title: Text(tr('Find friends')), onTap: () {
            Navigator.pop(ctx);
            push(context, const SearchScreen());
          }),
          if (Session.feature('discover'))
            ListTile(leading: const Icon(Icons.explore_rounded), title: Text(tr('Find places')), onTap: () {
              Navigator.pop(ctx);
              push(context, const DiscoverScreen());
            }),
          ListTile(leading: const Icon(Icons.notifications_rounded), title: Text(tr('Notifications')), onTap: () {
            Navigator.pop(ctx);
            push(context, const NotificationsScreen());
          }),
          ListTile(leading: const Icon(Icons.logout_rounded), title: Text(tr('Log out')), onTap: () {
            Navigator.pop(ctx);
            Session.logout();
          }),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    return Container(
      decoration: BoxDecoration(gradient: C.topWash),
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: C.blue,
          edgeOffset: 70,
          onRefresh: refresh,
          child: CustomScrollView(controller: _scroll, physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), slivers: [
            SliverToBoxAdapter(child: _topBar()),
            SliverToBoxAdapter(child: _stories()),
            if (_plans.isNotEmpty) SliverToBoxAdapter(child: _upcoming()),
            for (final m in _memories) SliverToBoxAdapter(child: _memory(m)),
            if (_error != null && feed == null)
              SliverToBoxAdapter(child: EmptyState(title: 'Hmm, no connection', body: _error!, action: PillButton('Try again', onTap: refresh)))
            else if (feed == null)
              SliverList.list(children: [
                for (var i = 0; i < 3; i++)
                  const Padding(padding: EdgeInsets.fromLTRB(14, 0, 14, 14), child: Shimmer(height: 380, radius: 30)),
              ])
            else if (feed.isEmpty)
              SliverToBoxAdapter(child: _emptyFeed())
            else
              SliverList.builder(
                itemCount: feed.length,
                itemBuilder: (_, i) => FadeSlideIn(
                  key: ValueKey(feed[i]['id']),
                  delay: Motion.s.stagger(i < 4 ? i : 0, 90),
                  child: PostCard(post: feed[i], onDeleted: refresh),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 120)), // room for the floating nav
          ]),
        ),
      ),
    );
  }

  Widget _topBar() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(children: [
          RoundButton(Icons.menu_rounded, tooltip: 'Menu', onTap: _menu),
          const SizedBox(width: 12),
          const Expanded(child: Text('linkup', style: TextStyle(fontFamily: 'Display', fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -1))),
          ValueListenableBuilder<int>(
            valueListenable: Live.unread,
            builder: (_, n, __) => Pressable(
              onTap: () => push(context, const NotificationsScreen()),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.line)),
                child: Row(children: [
                  Icon(n > 0 ? Icons.notifications_active_rounded : Icons.notifications_none_rounded, size: 20),
                  const SizedBox(width: 6),
                  AnimatedSwitcher(
                    duration: Motion.s.d(250),
                    transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                    child: Text('$n', key: ValueKey(n), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Hero(tag: 'search', child: RoundButton(Icons.search_rounded, tooltip: 'Search people', onTap: () => push(context, const SearchScreen()))),
        ]),
      );

  /// Stories row: "Your story" (new post) + friends who posted recently.
  Widget _stories() {
    final seen = <int>{};
    final authors = <Map<String, dynamic>>[];
    for (final p in _feed ?? const <Map<String, dynamic>>[]) {
      final a = Map<String, dynamic>.from(p['author'] as Map);
      if (a['id'] != Session.myId && seen.add(a['id'] as int)) authors.add({...a, 'thumb': ((p['media'] as List).first as Map)['thumb']});
    }
    return SizedBox(
      height: 132,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        itemCount: authors.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          if (i == 0) {
            return PopIn(
              child: Pressable(
                onTap: newPost,
                child: SizedBox(
                  width: 64,
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Stack(clipBehavior: Clip.none, children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16), boxShadow: C.soft(.14)),
                        child: ValueListenableBuilder(valueListenable: Session.me, builder: (_, m, __) => Avatar(m, size: 46, radius: .34)),
                      ),
                      Positioned(
                        right: -4,
                        bottom: -4,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(color: C.blue, shape: BoxShape.circle, border: Border.all(color: C.card, width: 3)),
                          child: const Icon(Icons.add, size: 12, color: Colors.white),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Text(tr('Your story'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: C.sub)),
                  ]),
                ),
              ),
            );
          }
          final a = authors[i - 1];
          return PopIn(
            delay: Motion.s.stagger(i, 80),
            child: Pressable(
              onTap: () => push(context, ProfileScreen(username: a['username'] as String)),
              child: SizedBox(
                width: 76,
                child: StoryRing(
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(19),
                      child: Stack(fit: StackFit.expand, children: [
                        isVideo(a['thumb'] as String?) ? AutoVideo('${a['thumb']}', still: true) : NetImage(a['thumb'] as String?),
                        Positioned(top: 5, left: 5, child: Avatar(a, size: 24, ring: true)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _upcoming() => SizedBox(
        height: 96,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          itemCount: _plans.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, i) {
            final p = _plans[i];
            final t = parseTime(p['starts_at']);
            final going = (p['rsvps']['in'] as List).length;
            final squad = p['squad'] as Map;
            return FadeSlideIn(
              delay: Motion.s.stagger(i, 70),
              from: const Offset(40, 0),
              child: Pressable(
                onTap: () async {
                  await push(context, PlanScreen(planId: p['id'] as int));
                  _loadPlans();
                },
                child: Container(
                  width: 250,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.line)),
                  child: Row(children: [
                    Container(
                      width: 54,
                      height: 58,
                      decoration: BoxDecoration(color: C.cloud, borderRadius: BorderRadius.circular(18)),
                      child: t == null
                          ? Center(child: Text(squad['emoji'] as String, style: const TextStyle(fontSize: 24)))
                          : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Text(weekday(t).toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: C.blue)),
                              Text('${t.day}', style: const TextStyle(fontFamily: 'Display', fontSize: 21, fontWeight: FontWeight.w800, height: 1.1)),
                            ]),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text('${p['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                        Text(
                          '$going in · ${t != null ? countdown(t) : squad['name']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: C.muted),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
            );
          },
        ),
      );

  /// "2 years ago today: Goa trip" with a few photos. Tap to open that photo dump.
  Widget _memory(Map<String, dynamic> m) => FadeSlideIn(
        child: Pressable(
          scale: .97,
          onTap: () async {
            try {
              final plan = Map<String, dynamic>.from(await Api.get('/plans/${m['plan_id']}') as Map);
              if (mounted) await push(context, DumpScreen(plan: plan));
            } catch (e) {
              if (mounted) toast(context, e);
            }
          },
          child: AppCard(
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('✨ ${tr('On this day')}', style: TextStyle(color: C.blue, fontWeight: FontWeight.w800, fontSize: 13)),
              const SizedBox(height: 4),
              Text('${m['title']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              Text('${m['years']} ${m['years'] == 1 ? 'year' : 'years'} ago · ${m['squad']}', style: TextStyle(color: C.muted, fontSize: 13)),
              const SizedBox(height: 12),
              Row(children: [
                for (final p in (m['pictures'] as List).cast<String>())
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ClipRRect(borderRadius: BorderRadius.circular(16), child: AspectRatio(aspectRatio: 1, child: NetImage(p))),
                    ),
                  ),
              ]),
            ]),
          ),
        ),
      );

  Widget _emptyFeed() => Column(children: [
        EmptyState(
          scene: SceneKind.dump,
          title: 'Your feed is empty',
          body: 'Follow friends to see their posts here, or share your first photo.',
          action: PillButton('Share a photo', icon: Icons.add_a_photo_rounded, onTap: newPost),
        ),
        if (_suggested.isNotEmpty) ...[
          const Heading('People in your squads'),
          for (final u in _suggested) UserRow({...u, 'is_following': false}),
        ],
      ]);
}
