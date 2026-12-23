import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/lang.dart';
import '../core/live.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import 'wrapped_screen.dart';

const _ideas = [
  "Who's most likely to be late?",
  "Who's most likely to become famous?",
  "Who's most likely to lose their phone?",
  "Who's most likely to cry at a movie?",
  "Who's most likely to cancel last minute?",
];

/// Squad → Fun: streak, badges, "most likely to" polls, leaderboard, Wrapped.
class FunView extends StatefulWidget {
  final Map<String, dynamic> squad;
  const FunView({super.key, required this.squad});
  @override
  State<FunView> createState() => _FunViewState();
}

class _FunViewState extends State<FunView> with AutomaticKeepAliveClientMixin {
  Map<String, dynamic>? _f;
  List<Map<String, dynamic>> _polls = [];
  String? _error;
  StreamSubscription? _sub;

  int get _id => widget.squad['id'] as int;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = Live.events.where((e) => e['type'] == 'fun_updated' && e['squad_id'] == _id).listen((_) => _load());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final f = await Api.get('/squads/$_id/fun') as Map;
      final p = await Api.get('/squads/$_id/fun-polls') as List;
      if (!mounted) return;
      setState(() {
        _f = Map<String, dynamic>.from(f);
        _polls = p.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _ask() async {
    final idea = _ideas[DateTime.now().millisecond % _ideas.length];
    final q = await askText(context, "Who's most likely to…", initial: idea, ok: 'Ask the squad');
    if (q == null || q.trim().isEmpty) return;
    try {
      await Api.post('/squads/$_id/fun-polls', {'question': q.trim()});
      await _load();
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _vote(Map<String, dynamic> poll, int userId) async {
    Motion.tick();
    try {
      final r = Map<String, dynamic>.from(await Api.post('/fun-polls/${poll['id']}/vote', {'user_id': userId}) as Map);
      if (!mounted) return;
      setState(() {
        final i = _polls.indexWhere((p) => p['id'] == r['id']);
        if (i >= 0) _polls[i] = r;
      });
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _delete(Map<String, dynamic> poll) async {
    if (!await confirm(context, 'Delete this question?', '${poll['question']}', yes: 'Delete', danger: true)) return;
    try {
      await Api.delete('/fun-polls/${poll['id']}');
      await _load();
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final f = _f;
    if (f == null) {
      return Center(
        child: _error == null
            ? const CircularProgressIndicator()
            : EmptyState(title: 'Hmm, no connection', body: _error!, action: PillButton('Try again', onTap: _load)),
      );
    }
    final badges = (f['badges'] as List).cast<Map>();
    return RefreshIndicator(
      color: C.blue,
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
        FadeSlideIn(child: _streakCard(f)),
        const SizedBox(height: 12),
        if (Session.feature('wrapped')) FadeSlideIn(delay: Motion.s.d(80), child: _wrappedCard()),
        Heading("Who's most likely to…",
            padding: const EdgeInsets.fromLTRB(6, 22, 0, 10),
            trailing: TextButton.icon(onPressed: _ask, icon: const Icon(Icons.add_rounded), label: Text(tr('Ask the squad')))),
        for (final (i, p) in _polls.indexed)
          FadeSlideIn(key: ValueKey(p['id']), delay: Motion.s.stagger(i, 60), child: _pollCard(p)),
        const Heading('Badges', padding: EdgeInsets.fromLTRB(6, 14, 6, 10)),
        if (badges.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(tr('Hang out in real life to earn badges.'), style: TextStyle(color: C.muted)),
          ),
        for (final (i, b) in badges.indexed)
          PopIn(
            delay: Motion.s.stagger(i, 70),
            child: AppCard(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              radius: 24,
              child: Row(children: [
                Text('${b['emoji']}', style: const TextStyle(fontSize: 30)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('${b['title']}'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    Text(tr('${b['why']}'), style: TextStyle(color: C.muted, fontSize: 12.5)),
                  ]),
                ),
                const SizedBox(width: 8),
                Avatar(Map<String, dynamic>.from(b['user'] as Map), size: 36),
              ]),
            ),
          ),
        const Heading('Leaderboard', padding: EdgeInsets.fromLTRB(6, 14, 6, 10)),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            for (final (i, r) in (f['leaderboard'] as List).cast<Map>().indexed)
              ListTile(
                leading: SizedBox(
                  width: 74,
                  child: Row(children: [
                    SizedBox(width: 30, child: Text(i < 3 ? const ['🥇', '🥈', '🥉'][i] : '${i + 1}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                    Avatar(Map<String, dynamic>.from(r['user'] as Map), size: 38),
                  ]),
                ),
                title: Text('${(r['user'] as Map)['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                trailing: CountUp(
                  value: r['points'] as int,
                  format: (v) => '${v.round()}',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: C.blue),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _streakCard(Map<String, dynamic> f) {
    final n = f['streak'] as int;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: C.night, borderRadius: BorderRadius.circular(30)),
      child: Row(children: [
        PopIn(child: Text(n > 0 ? '🔥' : '🌱', style: const TextStyle(fontSize: 46))),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('$n', style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w800, height: 1)),
              const SizedBox(width: 8),
              Flexible(child: Text(tr('week streak'), style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700))),
            ]),
            const SizedBox(height: 6),
            Text(
              n > 0
                  ? 'Meet up this week to keep it going. Best: ${f['longest_streak']}'
                  : 'Make a plan that two of you join, and your streak starts.',
              style: const TextStyle(color: Color(0xFFC9D6E8), fontSize: 13, height: 1.4),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _wrappedCard() => Pressable(
        onTap: () => push(context, WrappedScreen(squadId: _id)),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            gradient: const LinearGradient(colors: [Color(0xFF5A35C9), Color(0xFFC4305F)]),
          ),
          child: Row(children: [
            const Text('🎁', style: TextStyle(fontSize: 34)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Squad Wrapped'), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                Text(tr('Your year together'), style: const TextStyle(color: Colors.white, fontSize: 13)),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white),
          ]),
        ),
      );

  Widget _pollCard(Map<String, dynamic> p) {
    final voted = p['my_vote'] != null;
    final people = (p['people'] as List).cast<Map>();
    final total = p['total'] as int;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text('${p['question']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          if (p['can_delete'] == true || widget.squad['my_role'] == 'admin')
            IconButton(tooltip: tr('Delete'), icon: Icon(Icons.close_rounded, size: 18, color: C.muted), onPressed: () => _delete(p)),
        ]),
        const SizedBox(height: 4),
        Text(voted ? '$total ${total == 1 ? 'vote' : 'votes'}' : tr('Vote to see the results'), style: TextStyle(color: C.muted, fontSize: 12.5)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final u in people)
            Pressable(
              onTap: () => _vote(p, u['id'] as int),
              child: AnimatedContainer(
                duration: Motion.s.d(250),
                padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
                decoration: BoxDecoration(color: p['my_vote'] == u['id'] ? C.blue : C.cloud, borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Avatar(Map<String, dynamic>.from(u), size: 32),
                  const SizedBox(width: 8),
                  Text('${u['name']}${voted ? ' · ${u['votes']}' : ''}',
                      style: TextStyle(fontWeight: FontWeight.w700, color: p['my_vote'] == u['id'] ? Colors.white : C.ink)),
                ]),
              ),
            ),
        ]),
      ]),
    );
  }
}
