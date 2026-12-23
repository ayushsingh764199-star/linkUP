import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/live.dart';
import '../core/session.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../motion/scenes.dart';
import '../widgets/common.dart';
import 'chat_view.dart';
import 'create_plan_sheet.dart';
import 'fun_view.dart';
import 'money_view.dart';
import 'plan_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart' show ColorDots;

/// One squad: Chat · Plans · Money tabs with a sliding pill indicator.
class SquadScreen extends StatefulWidget {
  final int squadId;
  final bool showInvite;
  final int initialTab;
  const SquadScreen({super.key, required this.squadId, this.showInvite = false, this.initialTab = 0});
  @override
  State<SquadScreen> createState() => _SquadScreenState();
}

class _SquadScreenState extends State<SquadScreen> with SingleTickerProviderStateMixin {
  Map<String, dynamic>? _s;
  final bool _fun = Session.feature('fun');
  late final TabController _tabs = TabController(length: _fun ? 4 : 3, vsync: this, initialIndex: widget.initialTab.clamp(0, _fun ? 3 : 2).toInt(), animationDuration: Motion.s.d(350));

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (widget.showInvite && mounted) _invite();
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await Api.get('/squads/${widget.squadId}');
      if (mounted) setState(() => _s = Map<String, dynamic>.from(s as Map));
    } catch (e) {
      if (mounted) {
        toast(context, e);
        Navigator.pop(context);
      }
    }
  }

  void _invite() {
    final s = _s!;
    final link = joinLink(s['invite_code'] as String);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Invite to ${s['emoji']} ${s['name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            if (link != null)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                child: QrImageView(data: link, size: 170),
              ),
            PopIn(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
                decoration: BoxDecoration(color: C.cloud, borderRadius: BorderRadius.circular(18)),
                child: Text(s['invite_code'] as String,
                    style: TextStyle(fontFamily: 'Display', fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 6, color: C.blue)),
              ),
            ),
            const SizedBox(height: 8),
            Text(tr('Friends tap + → Join a squad, then type this code'), style: TextStyle(color: C.muted)),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(
                child: PillButton('Copy', dark: true, icon: Icons.copy_rounded, onTap: () {
                  Clipboard.setData(ClipboardData(text: s['invite_code'] as String));
                  Navigator.pop(ctx);
                  toast(context, 'Code copied');
                }),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PillButton('Share', icon: Icons.ios_share_rounded, onTap: () {
                  Share.share('Join my squad "${s['name']}" on LinkUp 🔗 Code: ${s['invite_code']}${link == null ? '' : '\n$link'}');
                }),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  void _settings() {
    final s = _s!;
    final admin = s['my_role'] == 'admin';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .7,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            Text('${s['emoji']} ${s['name']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            ListTile(leading: const Icon(Icons.person_add_rounded), title: Text(tr('Invite friends')), onTap: () {
              Navigator.pop(ctx);
              _invite();
            }),
            SwitchListTile(
              secondary: const Icon(Icons.notifications_off_rounded),
              title: Text(tr('Mute notifications')),
              value: s['muted'] == true,
              onChanged: (v) async {
                Navigator.pop(ctx);
                await _patch({'muted': v});
              },
            ),
            if (admin)
              ListTile(leading: const Icon(Icons.edit_rounded), title: Text(tr('Rename squad')), onTap: () async {
                Navigator.pop(ctx);
                final name = await askText(context, 'Rename squad', initial: s['name'] as String);
                if (name != null && name.trim().isNotEmpty) await _patch({'name': name.trim()});
              }),
            if (admin)
              ListTile(leading: const Icon(Icons.refresh_rounded), title: Text(tr('New invite code')), onTap: () async {
                Navigator.pop(ctx);
                final r = await Api.post('/squads/${widget.squadId}/rotate-code');
                setState(() => _s = Map<String, dynamic>.from(r as Map));
                _invite();
              }),
            if (admin) ...[
              const Heading('Squad colour', padding: EdgeInsets.fromLTRB(4, 14, 4, 10)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ColorDots(selected: s['color'] as String? ?? 'blue', onPick: (name) {
                  Navigator.pop(ctx);
                  _patch({'color': name});
                }),
              ),
            ],
            const Heading('Members', padding: EdgeInsets.fromLTRB(4, 16, 4, 6)),
            for (final m in (s['members'] as List).cast<Map>())
              ListTile(
                leading: Avatar(Map<String, dynamic>.from(m), size: 40),
                title: Text('${m['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('@${m['username']}${m['role'] == 'admin' ? ' · admin' : ''}'),
                onTap: () {
                  Navigator.pop(ctx);
                  push(context, ProfileScreen(username: m['username'] as String));
                },
                trailing: admin && m['id'] != Session.myId
                    ? PopupMenuButton<String>(
                        onSelected: (v) async {
                          Navigator.pop(ctx);
                          try {
                            final r = v == 'admin'
                                ? await Api.post('/squads/${widget.squadId}/members/${m['id']}/admin')
                                : await Api.delete('/squads/${widget.squadId}/members/${m['id']}');
                            setState(() => _s = Map<String, dynamic>.from(r as Map));
                          } catch (e) {
                            if (mounted) toast(context, e);
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'admin', child: Text(tr('Make admin'))),
                          PopupMenuItem(value: 'remove', child: Text(tr('Remove from squad'))),
                        ],
                      )
                    : null,
              ),
            const SizedBox(height: 10),
            ListTile(
              leading: const Icon(Icons.exit_to_app_rounded, color: C.heart),
              title: Text(tr('Leave squad'), style: TextStyle(color: C.heart, fontWeight: FontWeight.w700)),
              onTap: () async {
                Navigator.pop(ctx);
                if (!await confirm(context, 'Leave ${s['name']}?', 'You can rejoin with the code later.', yes: 'Leave', danger: true)) return;
                await Api.post('/squads/${widget.squadId}/leave');
                if (mounted) Navigator.pop(context);
              },
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _patch(Map<String, dynamic> body) async {
    try {
      final r = await Api.patch('/squads/${widget.squadId}', body);
      setState(() => _s = Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Container(
        decoration: BoxDecoration(gradient: C.topWash),
        child: SafeArea(
          child: s == null
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    child: Row(children: [
                      RoundButton(Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.pop(context)),
                      const SizedBox(width: 10),
                      Hero(
                        tag: 'squad-${s['id']}',
                        child: Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: C.accentOf(s['color'] as String? ?? 'blue'), borderRadius: BorderRadius.circular(16)),
                          child: Text(s['emoji'] as String, style: const TextStyle(fontSize: 22)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                          _OnlineLine(squad: s),
                        ]),
                      ),
                      RoundButton(Icons.person_add_alt_rounded, tooltip: 'Invite', onTap: _invite),
                      const SizedBox(width: 8),
                      RoundButton(Icons.more_horiz_rounded, tooltip: 'Squad settings', onTap: _settings),
                    ]),
                  ),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(color: C.cloud, borderRadius: BorderRadius.circular(14)),
                    child: TabBar(
                      controller: _tabs,
                      dividerColor: Colors.transparent,
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicator: BoxDecoration(color: C.dark ? C.edge : C.night, borderRadius: BorderRadius.circular(11)),
                      labelColor: Colors.white,
                      unselectedLabelColor: C.sub,
                      labelStyle: const TextStyle(fontWeight: FontWeight.w700),
                      splashBorderRadius: BorderRadius.circular(11),
                      tabs: [for (final t in ['Chat', 'Plans', 'Money', if (_fun) 'Fun']) Tab(text: tr(t), height: 40)],
                    ),
                  ),
                  Expanded(
                    child: TabBarView(controller: _tabs, children: [
                      ChatView(squad: s),
                      _PlansTab(squad: s),
                      MoneyView(squadId: s['id'] as int),
                      if (_fun) FunView(squad: s),
                    ]),
                  ),
                ]),
        ),
      ),
    );
  }
}

/// A link that opens the web app and joins the squad. Null while the server is only on this PC.
String? joinLink(String code) {
  final host = Uri.tryParse(Api.base)?.host ?? '';
  if (host.isEmpty || {'localhost', '127.0.0.1', '10.0.2.2'}.contains(host)) return null;
  return '${Api.base}/app/?join=$code';
}

/// "4 members · 2 online" — updates live.
class _OnlineLine extends StatelessWidget {
  final Map<String, dynamic> squad;
  const _OnlineLine({required this.squad});

  @override
  Widget build(BuildContext context) {
    final online = (squad['online'] as List).length;
    final total = (squad['members'] as List).length;
    return Text(
      '$total members${online > 0 ? ' · $online online' : ''}',
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: online > 0 ? C.green : C.muted),
    );
  }
}

class _PlansTab extends StatefulWidget {
  final Map<String, dynamic> squad;
  const _PlansTab({required this.squad});
  @override
  State<_PlansTab> createState() => _PlansTabState();
}

class _PlansTabState extends State<_PlansTab> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>>? _plans;
  StreamSubscription? _sub;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = Live.events
        .where((e) => e['type'] == 'plan_updated' && e['squad_id'] == widget.squad['id'])
        .listen((_) => _load());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Api.get('/squads/${widget.squad['id']}/plans') as List;
      if (mounted) setState(() => _plans = r.map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final plans = _plans;
    return Stack(children: [
      if (plans == null)
        const Center(child: CircularProgressIndicator())
      else if (plans.isEmpty)
        const Center(child: EmptyState(scene: SceneKind.plan, title: 'No plans yet', body: 'Start one — a poll settles the date in minutes.'))
      else
        RefreshIndicator(
          color: C.blue,
          onRefresh: _load,
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
            itemCount: plans.length,
            itemBuilder: (_, i) => FadeSlideIn(
              key: ValueKey(plans[i]['id']),
              delay: Motion.s.stagger(i, 60),
              child: PlanTile(plan: plans[i], onBack: _load),
            ),
          ),
        ),
      Positioned(
        left: 16,
        right: 16,
        bottom: 16,
        child: PillButton('New plan', icon: Icons.add_rounded, onTap: () async {
          await showCreatePlanSheet(context, squadId: widget.squad['id'] as int);
          _load();
        }),
      ),
    ]);
  }
}

/// Plan card used in lists: date block, title, going count, poll status.
class PlanTile extends StatelessWidget {
  final Map<String, dynamic> plan;
  final VoidCallback? onBack;
  const PlanTile({super.key, required this.plan, this.onBack});

  @override
  Widget build(BuildContext context) {
    final t = parseTime(plan['starts_at']);
    final poll = plan['poll'] as Map;
    final going = (plan['rsvps']['in'] as List).length;
    final winner = poll['winner'] as Map?;
    return Pressable(
      scale: .97,
      onTap: () async {
        await push(context, PlanScreen(planId: plan['id'] as int));
        onBack?.call();
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.line)),
        child: Row(children: [
          Container(
            width: 56,
            height: 60,
            decoration: BoxDecoration(color: C.cloud, borderRadius: BorderRadius.circular(18)),
            child: t == null
                ? Icon(Icons.how_to_vote_rounded, color: C.blue)
                : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(monthShort(t).toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: C.blue)),
                    Text('${t.day}', style: const TextStyle(fontFamily: 'Display', fontSize: 22, fontWeight: FontWeight.w800, height: 1.1)),
                  ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(plan['title'] as String, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(
                [
                  '$going in',
                  if (plan['repeat_weekly'] == true) '🔁',
                  if (t != null) countdown(t),
                  if (winner != null) '🏆 ${winner['label']}' else if ((poll['options'] as List).isNotEmpty) 'poll open',
                ].join(' · '),
                style: TextStyle(fontSize: 12, color: C.muted),
              ),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: C.muted),
        ]),
      ),
    );
  }
}
