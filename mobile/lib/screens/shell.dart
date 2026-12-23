import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/lang.dart';
import '../core/live.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import '../widgets/nav_bar.dart';
import 'create_plan_sheet.dart';
import 'home_screen.dart';
import 'navigate.dart';
import 'discover_screen.dart';
import 'profile_screen.dart';
import 'squad_screen.dart';
import 'squads_screen.dart';

/// The main app after login: 3 tabs + the floating nav + live notification banners.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 1;
  bool _plusOpen = false;
  final _home = GlobalKey<HomeScreenState>();
  final _squads = GlobalKey<SquadsScreenState>();
  StreamSubscription? _sub;
  Map<String, dynamic>? _banner;
  Timer? _bannerTimer;
  int _unreadChats = 0;

  static bool _linkUsed = false; // an invite link counts once per visit

  /// Opened from an invite link (…/app/?join=CODE): offer to join that squad.
  Future<void> _joinFromLink() async {
    final code = kIsWeb ? Uri.base.queryParameters['join'] : null;
    if (code == null || _linkUsed) return;
    _linkUsed = true;
    if (!await confirm(context, 'Join this squad?', 'Invite code: $code', yes: 'Join')) return;
    try {
      final s = await Api.post('/squads/join', {'code': code}) as Map;
      _squads.currentState?.refresh();
      if (mounted) await push(context, SquadScreen(squadId: s['id'] as int));
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _joinFromLink());
    _sub = Live.events.listen((e) {
      if (e['type'] == 'notification') {
        final n = Map<String, dynamic>.from(e['notification'] as Map);
        if (n['kind'] == 'message' || n['kind'] == 'mention') setState(() => _unreadChats++);
        _showBanner(n);
      } else if (e['type'] == 'message') {
        _squads.currentState?.refresh();
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _bannerTimer?.cancel();
    super.dispose();
  }

  void _showBanner(Map<String, dynamic> n) {
    _bannerTimer?.cancel();
    setState(() => _banner = n);
    _bannerTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  void _setTab(int i) {
    if (i == _tab) return;
    setState(() {
      _tab = i;
      if (i == 0) _unreadChats = 0;
    });
  }

  Future<void> _plus() async {
    setState(() => _plusOpen = true);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (i, item) in [
              ('post', Icons.add_a_photo_rounded, 'New post', 'Share photos with followers'),
              ('plan', Icons.event_available_rounded, 'New plan', 'Poll, RSVP, checklist'),
              ('squad', Icons.group_add_rounded, 'New squad', 'Start a friend group'),
              ('join', Icons.key_rounded, 'Join a squad', 'Got a code from a friend?'),
              if (Session.feature('discover')) ('places', Icons.explore_rounded, 'Find places', 'Cafés, movies, parks and more'),
            ].indexed)
              FadeSlideIn(
                delay: Motion.s.stagger(i, 45),
                from: const Offset(0, 20),
                child: Pressable(
                  onTap: () => Navigator.pop(ctx, item.$1),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: C.tint, borderRadius: BorderRadius.circular(22)),
                    child: Row(children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(color: i == 0 ? C.blue : C.night, borderRadius: BorderRadius.circular(16)),
                        child: Icon(item.$2, color: Colors.white),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tr(item.$3), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                          Text(tr(item.$4), style: TextStyle(color: C.muted, fontSize: 12)),
                        ]),
                      ),
                      Icon(Icons.chevron_right_rounded, color: C.muted),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _plusOpen = false);
    switch (choice) {
      case 'post':
        _setTab(1);
        _home.currentState?.newPost();
      case 'places':
        await push(context, const DiscoverScreen());
      case 'plan':
        await showCreatePlanSheet(context);
        _home.currentState?.refresh();
      case 'squad':
        _setTab(0);
        await createSquadDialog(context);
        _squads.currentState?.refresh();
      case 'join':
        _setTab(0);
        await joinSquadDialog(context);
        _squads.currentState?.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: C.bg,
      body: Stack(children: [
        // Tabs fade + slide between each other; IndexedStack keeps each tab's scroll position.
        Positioned.fill(
          child: IndexedStack(index: _tab, children: [
            _TabFade(active: _tab == 0, child: SquadsScreen(key: _squads)),
            _TabFade(active: _tab == 1, child: HomeScreen(key: _home, onOpenSquads: () => _setTab(0))),
            _TabFade(active: _tab == 2, child: const ProfileScreen(isTab: true)),
          ]),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: bottom + 16,
          child: FadeSlideIn(
            from: const Offset(0, 60),
            delay: Motion.s.d(250),
            child: FloatingNav(index: _tab, onTab: _setTab, onPlus: _plus, plusOpen: _plusOpen, squadsBadge: _unreadChats),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: bottom + 92,
          child: ValueListenableBuilder<bool>(
            valueListenable: Api.offline,
            builder: (_, off, __) => IgnorePointer(
              child: AnimatedOpacity(
                opacity: off ? 1.0 : 0.0,
                duration: Motion.s.d(250),
                child: Center(child: Chip2(tr("Offline: showing what's saved"), icon: Icons.cloud_off_rounded, bg: C.sparkBg, fg: C.sparkInk)),
              ),
            ),
          ),
        ),
        // Live in-app banner for new notifications (slides down from the top).
        AnimatedPositioned(
          duration: Motion.s.d(450),
          curve: Motion.s.springy ? Curves.easeOutBack : Curves.easeOut,
          left: 12,
          right: 12,
          top: _banner == null ? -140 : MediaQuery.paddingOf(context).top + 8,
          child: _banner == null
              ? const SizedBox.shrink()
              : Pressable(
                  onTap: () {
                    final n = _banner!;
                    setState(() => _banner = null);
                    openTarget(context, Map<String, dynamic>.from(n['data'] as Map));
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: C.night, borderRadius: BorderRadius.circular(24), boxShadow: C.deep(.35)),
                    child: Row(children: [
                      const LinkUpLogo(size: 36, animate: false),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${_banner!['title']}', maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                          if ('${_banner!['body']}'.isNotEmpty)
                            Text('${_banner!['body']}', maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Color(0xFFC9D6E8), fontSize: 13)),
                        ]),
                      ),
                    ]),
                  ),
                ),
        ),
      ]),
    );
  }
}

/// Plays a short fade/slide whenever a tab becomes active.
class _TabFade extends StatelessWidget {
  final bool active;
  final Widget child;
  const _TabFade({required this.active, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: active ? 1.0 : 0.0,
        duration: Motion.s.d(260),
        child: AnimatedSlide(
          offset: active ? Offset.zero : const Offset(0, .02),
          duration: Motion.s.d(320),
          curve: Curves.easeOutCubic,
          child: child,
        ),
      );
}
