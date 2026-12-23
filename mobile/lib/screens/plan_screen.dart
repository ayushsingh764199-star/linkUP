import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/live.dart';
import '../core/session.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import '../widgets/location_card.dart';
import 'dump_screen.dart';
import 'money_view.dart';

/// One plan. Motion: poll bars grow with a spring, your vote ripples, the RSVP pill
/// morphs colour, "I'm in" fires confetti, the countdown ticks live.
class PlanScreen extends StatefulWidget {
  final int planId;
  const PlanScreen({super.key, required this.planId});
  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  Map<String, dynamic>? _p;
  StreamSubscription? _sub;
  Timer? _tick;
  final _confetti = GlobalKey<BurstState>();
  final _newOption = TextEditingController();
  final _newItem = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    _sub = Live.events.where((e) => e['type'] == 'plan_updated' && e['plan_id'] == widget.planId).listen((_) => _load());
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {}); // refresh countdown text
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await Api.get('/plans/${widget.planId}');
      if (mounted) setState(() => _p = Map<String, dynamic>.from(p as Map));
    } catch (e) {
      if (mounted) {
        toast(context, e);
        if (_p == null) Navigator.pop(context);
      }
    }
  }

  Future<void> _do(Future<dynamic> call) async {
    try {
      final p = await call;
      if (mounted) setState(() => _p = Map<String, dynamic>.from(p as Map));
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  void _rsvp(String status) {
    if (status == 'in' && _p?['my_rsvp'] != 'in') {
      Motion.thump();
      _confetti.currentState?.fire();
    }
    _do(Api.put('/plans/${widget.planId}/rsvp', {'status': status}));
  }

  Future<void> _addToCalendar() async {
    final p = _p!;
    final t = parseTime(p['starts_at']);
    if (t == null) {
      toast(context, 'Set a time first');
      return;
    }
    String fmt(DateTime d) => '${d.toUtc().toIso8601String().replaceAll(RegExp(r'[-:]'), '').split('.').first}Z';
    final url = Uri.https('calendar.google.com', '/calendar/render', {
      'action': 'TEMPLATE',
      'text': p['title'],
      'dates': '${fmt(t)}/${fmt(t.add(const Duration(hours: 3)))}',
      'location': p['location'],
      'details': 'Planned on LinkUp with ${(p['squad'] as Map)['name']}',
    });
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  Future<void> _more() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.campaign_rounded), title: Text(tr("Nudge people who haven't answered")), onTap: () => Navigator.pop(ctx, 'nudge')),
          ListTile(leading: const Icon(Icons.ios_share_rounded), title: Text(tr('Share plan')), onTap: () => Navigator.pop(ctx, 'share')),
          if (_p?['repeat_weekly'] == true)
            ListTile(leading: const Icon(Icons.repeat_rounded), title: Text(tr('Stop repeating')), onTap: () => Navigator.pop(ctx, 'once')),
          ListTile(leading: const Icon(Icons.calendar_month_rounded), title: Text(tr('Add to calendar')), onTap: () => Navigator.pop(ctx, 'cal')),
          ListTile(leading: const Icon(Icons.edit_calendar_rounded), title: Text(tr('Change time')), onTap: () => Navigator.pop(ctx, 'time')),
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded, color: C.heart),
            title: Text(tr('Delete plan'), style: TextStyle(color: C.heart)),
            onTap: () => Navigator.pop(ctx, 'delete'),
          ),
        ]),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'nudge':
        try {
          final r = await Api.post('/plans/${widget.planId}/nudge');
          if (mounted) toast(context, 'Nudged ${(r as Map)['nudged']} people 👀');
        } catch (e) {
          if (mounted) toast(context, e);
        }
      case 'share':
        final p = _p!;
        final t = parseTime(p['starts_at']);
        await Share.share([
          '${p['title']}',
          if (t != null) whenLabel(t),
          if ('${p['location']}'.isNotEmpty) '📍 ${p['location']}',
          'Planned on LinkUp',
        ].join('\n'));
      case 'once':
        await _do(Api.patch('/plans/${widget.planId}', {'stop_repeating': true}));
      case 'cal':
        await _addToCalendar();
      case 'time':
        final now = DateTime.now();
        final d = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 730)));
        if (d == null || !mounted) return;
        final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 19, minute: 0));
        if (t == null) return;
        await _do(Api.patch('/plans/${widget.planId}',
            {'starts_at': DateTime(d.year, d.month, d.day, t.hour, t.minute).toUtc().toIso8601String()}));
      case 'delete':
        if (!await confirm(context, 'Delete this plan?', 'Poll, RSVPs and checklist go too.', yes: 'Delete', danger: true)) return;
        try {
          await Api.delete('/plans/${widget.planId}');
          if (mounted) Navigator.pop(context);
        } catch (e) {
          if (mounted) toast(context, e);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: C.topWash),
        child: SafeArea(
          child: p == null
              ? const Center(child: CircularProgressIndicator())
              : Stack(children: [
                  RefreshIndicator(
                    color: C.blue,
                    onRefresh: _load,
                    child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 110), children: [
                      _top(p),
                      _hero(p),
                      _rsvpCard(p),
                      if ((p['poll']['options'] as List).isNotEmpty) _pollCard(p),
                      _checklistCard(p),
                      if (Session.feature('live_location')) LocationCard(plan: p),
                    ]),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 16,
                    child: Row(children: [
                      Expanded(
                        child: PillButton('Split ${p['spent_paise'] > 0 ? rupees(p['spent_paise'] as int) : 'costs'}', dark: true,
                            onTap: () => push(context, MoneyScreen(squadId: (p['squad'] as Map)['id'] as int, planId: p['id'] as int))),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: PillButton('Photo dump${p['photo_count'] > 0 ? ' · ${p['photo_count']}' : ''}',
                            onTap: () async {
                              await push(context, DumpScreen(plan: p));
                              _load();
                            }),
                      ),
                    ]),
                  ),
                ]),
        ),
      ),
    );
  }

  Widget _top(Map<String, dynamic> p) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
        child: Row(children: [
          RoundButton(Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.pop(context)),
          const SizedBox(width: 12),
          Expanded(
            child: Text('${(p['squad'] as Map)['name']} ${(p['squad'] as Map)['emoji']}',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.sub)),
          ),
          RoundButton(Icons.more_horiz_rounded, tooltip: 'Plan options', onTap: _more),
        ]),
      );

  Widget _hero(Map<String, dynamic> p) {
    final t = parseTime(p['starts_at']);
    final people = Map<String, dynamic>.from(p['people'] as Map);
    final going = (p['rsvps']['in'] as List).map((id) => Map<String, dynamic>.from((people['$id'] ?? {'id': id, 'name': '?'}) as Map)).toList();
    return FadeSlideIn(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p['title'] as String, style: const TextStyle(fontFamily: 'Display', fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.1)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (t != null) Chip2('${whenLabel(t)} · ${countdown(t)}', icon: Icons.schedule_rounded),
            if (p['repeat_weekly'] == true) Chip2(tr('Every week'), icon: Icons.repeat_rounded),
            if ((p['location'] as String).isNotEmpty)
              Pressable(
                onTap: () => launchUrl(Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': p['location']}),
                    mode: LaunchMode.externalApplication),
                child: Chip2(p['location'] as String, icon: Icons.place_rounded),
              ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            AvatarStack(going, size: 32),
            const SizedBox(width: 10),
            Text('${going.length} going', style: TextStyle(fontWeight: FontWeight.w700, color: C.sub)),
          ]),
        ]),
      ),
    );
  }

  Widget _rsvpCard(Map<String, dynamic> p) {
    final mine = p['my_rsvp'] as String?;
    return FadeSlideIn(
      delay: Motion.s.d(80),
      child: Burst(
        key: _confetti,
        child: AppCard(
          margin: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('You in?'), style: TextStyle(fontWeight: FontWeight.w700, color: C.muted)),
            const SizedBox(height: 10),
            Row(children: [
              for (final (key, label) in const [('in', "I'm in 🙌"), ('maybe', 'Maybe 🤔'), ('out', 'Out 😔')])
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: key == 'out' ? 0 : 8),
                    child: Pressable(
                      onTap: () => _rsvp(key),
                      child: AnimatedContainer(
                        duration: Motion.s.d(300),
                        curve: Curves.easeOutCubic,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: mine == key ? (key == 'out' ? C.night : C.blue) : C.cloud,
                          borderRadius: BorderRadius.circular(99),
                          boxShadow: mine == key ? [BoxShadow(color: C.blue.withOpacity(.3), blurRadius: 16, offset: const Offset(0, 6))] : null,
                        ),
                        child: AnimatedDefaultTextStyle(
                          duration: Motion.s.d(300),
                          style: TextStyle(fontFamily: 'Body', fontWeight: FontWeight.w700, fontSize: 13.5, color: mine == key ? Colors.white : C.blue),
                          child: Text(tr(label)),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _pollCard(Map<String, dynamic> p) {
    final poll = Map<String, dynamic>.from(p['poll'] as Map);
    final options = (poll['options'] as List).cast<Map>();
    final top = options.fold<int>(1, (m, o) => (o['votes'] as int) > m ? o['votes'] as int : m);
    final closed = poll['closed'] == true;
    final closes = parseTime(poll['closes_at']);
    final winner = poll['winner'] as Map?;
    final people = Map<String, dynamic>.from(p['people'] as Map);
    return FadeSlideIn(
      delay: Motion.s.d(160),
      child: AppCard(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(poll['question'] as String, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
            if (closed)
              Chip2(tr('closed'), bg: C.cloud, fg: C.muted)
            else if (closes != null)
              Chip2('closes ${countdown(closes)}', bg: C.sparkBg, fg: C.sparkInk),
          ]),
          if (winner != null)
            PopIn(
              child: Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: C.greenBg, borderRadius: BorderRadius.circular(18)),
                child: Row(children: [
                  const Text('🏆', style: TextStyle(fontSize: 20)),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Winner: ${winner['label']}', style: TextStyle(fontWeight: FontWeight.w800, color: C.green))),
                ]),
              ),
            ),
          const SizedBox(height: 6),
          for (final o in options)
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: closed
                  ? null
                  : () {
                      Motion.tick();
                      _do(Api.post('/plans/${widget.planId}/options/${o['id']}/vote'));
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    AnimatedContainer(
                      duration: Motion.s.d(250),
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: o['voted'] == true ? C.blue : C.card,
                        border: Border.all(color: o['voted'] == true ? C.blue : C.edge, width: 2),
                      ),
                      child: o['voted'] == true ? const Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text('${o['label']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                    AnimatedSwitcher(
                      duration: Motion.s.d(250),
                      transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                      child: Text('${o['votes']}', key: ValueKey(o['votes']), style: TextStyle(fontWeight: FontWeight.w800, color: C.sub)),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  SpringBar(fraction: (o['votes'] as int) / top, color: (o['votes'] as int) == top && top > 0 ? C.blue : C.sky),
                  if ((o['voters'] as List).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        (o['voters'] as List).map((id) => (people['$id'] as Map?)?['name'] ?? 'someone').join(', '),
                        style: TextStyle(fontSize: 12, color: C.muted),
                      ),
                    ),
                ]),
              ),
            ),
          if (!closed && options.length < 10)
            TextField(
              controller: _newOption,
              textInputAction: TextInputAction.done,
              onSubmitted: (v) {
                if (v.trim().isEmpty) return;
                _newOption.clear();
                _do(Api.post('/plans/${widget.planId}/options', {'label': v.trim()}));
              },
              decoration: InputDecoration(hintText: tr('+ Add an option'), filled: false, border: InputBorder.none, focusedBorder: InputBorder.none),
            ),
        ]),
      ),
    );
  }

  Widget _checklistCard(Map<String, dynamic> p) {
    final items = (p['checklist'] as List).cast<Map>();
    return FadeSlideIn(
      delay: Motion.s.d(240),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr("Who's bringing what"), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (final it in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Pressable(
                  onTap: () => _do(Api.patch('/checklist/${it['id']}', {'done': !(it['done'] as bool)})),
                  child: AnimatedContainer(
                    duration: Motion.s.d(250),
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: it['done'] == true ? C.blue : C.card,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: it['done'] == true ? C.blue : C.edge, width: 2),
                    ),
                    child: it['done'] == true ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AnimatedDefaultTextStyle(
                    duration: Motion.s.d(250),
                    style: TextStyle(
                      fontFamily: 'Body',
                      fontSize: 15,
                      color: it['done'] == true ? C.muted : C.ink,
                      decoration: it['done'] == true ? TextDecoration.lineThrough : TextDecoration.none,
                    ),
                    child: Text('${it['text']}'),
                  ),
                ),
                if (it['claimed_by'] != null)
                  Pressable(
                    onTap: (it['claimed_by'] as Map)['id'] == Session.myId
                        ? () => _do(Api.patch('/checklist/${it['id']}', {'claim': false}))
                        : null,
                    child: Row(children: [
                      Avatar(Map<String, dynamic>.from(it['claimed_by'] as Map), size: 22),
                      const SizedBox(width: 6),
                      Text('${(it['claimed_by'] as Map)['name']}', style: TextStyle(fontSize: 12, color: C.muted)),
                    ]),
                  )
                else
                  TextButton(
                    onPressed: () => _do(Api.patch('/checklist/${it['id']}', {'claim': true})),
                    child: Text(tr("I'll bring it"), style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
              ]),
            ),
          TextField(
            controller: _newItem,
            textInputAction: TextInputAction.done,
            onSubmitted: (v) {
              if (v.trim().isEmpty) return;
              _newItem.clear();
              _do(Api.post('/plans/${widget.planId}/checklist', {'text': v.trim()}));
            },
            decoration: InputDecoration(hintText: tr('+ Add something to bring'), filled: false, border: InputBorder.none, focusedBorder: InputBorder.none),
          ),
        ]),
      ),
    );
  }
}
