import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../motion/scenes.dart';
import '../widgets/common.dart';
import 'squad_screen.dart';

Future<void> createSquadDialog(BuildContext context) async {
  final name = await askText(context, 'Name your squad', hint: 'Goa Gang 🌴', ok: 'Create');
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  // Pull a leading emoji out of the name if they typed one ("🌴 Goa Gang").
  final trimmed = name.trim();
  final first = trimmed.characters.first;
  final hasEmoji = first.runes.first > 0x2000;
  try {
    final s = await Api.post('/squads', {
      'name': hasEmoji ? trimmed.characters.skip(1).toString().trim() : trimmed,
      if (hasEmoji) 'emoji': first,
    });
    if (context.mounted) await push(context, SquadScreen(squadId: (s as Map)['id'] as int, showInvite: true));
  } catch (e) {
    if (context.mounted) toast(context, e);
  }
}

Future<void> joinSquadDialog(BuildContext context) async {
  final code = await askText(context, 'Enter squad code', hint: 'e.g. K7P2QX', ok: 'Join');
  if (code == null || code.trim().isEmpty || !context.mounted) return;
  try {
    final s = await Api.post('/squads/join', {'code': code.trim()});
    if (context.mounted) await push(context, SquadScreen(squadId: (s as Map)['id'] as int));
  } catch (e) {
    if (context.mounted) toast(context, e);
  }
}

/// All your squads, most recent chat first, with unread badges and who's online.
class SquadsScreen extends StatefulWidget {
  const SquadsScreen({super.key});
  @override
  State<SquadsScreen> createState() => SquadsScreenState();
}

class SquadsScreenState extends State<SquadsScreen> {
  List<Map<String, dynamic>>? _squads;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    try {
      final r = await Api.get('/squads') as List;
      if (mounted) setState(() => _squads = r.map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (e) {
      if (mounted && _squads == null) setState(() => _squads = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final squads = _squads;
    return Container(
      decoration: BoxDecoration(gradient: C.topWash),
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: C.blue,
          onRefresh: refresh,
          child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
                child: Row(children: [
                  Expanded(child: Text(tr('Squads'), style: TextStyle(fontFamily: 'Display', fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -1))),
                  RoundButton(Icons.key_rounded, tooltip: 'Join with code', onTap: () async {
                    await joinSquadDialog(context);
                    refresh();
                  }),
                  const SizedBox(width: 10),
                  RoundButton(Icons.add_rounded, tooltip: 'New squad', dark: true, onTap: () async {
                    await createSquadDialog(context);
                    refresh();
                  }),
                ]),
              ),
            ),
            if (squads == null)
              SliverList.list(children: [
                for (var i = 0; i < 5; i++) const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 10), child: Shimmer(height: 78)),
              ])
            else if (squads.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  scene: SceneKind.chat,
                  title: 'No squads yet',
                  body: 'Make one for your friend group and share the code — or join with a code.',
                  action: PillButton('Create a squad', icon: Icons.group_add_rounded, onTap: () async {
                    await createSquadDialog(context);
                    refresh();
                  }),
                ),
              )
            else
              SliverList.builder(
                itemCount: squads.length,
                itemBuilder: (_, i) => FadeSlideIn(
                  key: ValueKey(squads[i]['id']),
                  delay: Motion.s.stagger(i, 50),
                  from: const Offset(0, 20),
                  child: _SquadTile(squads[i], onBack: refresh),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 120)),
          ]),
        ),
      ),
    );
  }
}

class _SquadTile extends StatelessWidget {
  final Map<String, dynamic> s;
  final VoidCallback onBack;
  const _SquadTile(this.s, {required this.onBack});

  @override
  Widget build(BuildContext context) {
    final last = s['last_message'] as Map?;
    final unread = s['unread'] as int? ?? 0;
    final online = (s['online'] as List).length;
    return Pressable(
      scale: .97,
      onTap: () async {
        await push(context, SquadScreen(squadId: s['id'] as int));
        onBack();
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
        child: Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 54,
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: C.accentOf(s['color'] as String? ?? 'blue'), borderRadius: BorderRadius.circular(16)),
              child: Text(s['emoji'] as String, style: const TextStyle(fontSize: 26)),
            ),
            if (online > 0)
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(color: const Color(0xFF3ECF8E), shape: BoxShape.circle, border: Border.all(color: C.bg, width: 3)),
                ),
              ),
          ]),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(s['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
                ),
                if (s['muted'] == true) Icon(Icons.notifications_off_rounded, size: 15, color: C.muted),
                if (last != null) Text('  ${timeAgo(last['at'])}', style: TextStyle(color: C.muted, fontSize: 12)),
              ]),
              const SizedBox(height: 3),
              Row(children: [
                Expanded(
                  child: Text(
                    last == null ? '${(s['members'] as List).length} members · say hi 👋' : '${last['by']}: ${last['text']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: unread > 0 ? C.ink : C.muted, fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w400, fontSize: 13),
                  ),
                ),
                CountBadge(unread, color: C.blue),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
