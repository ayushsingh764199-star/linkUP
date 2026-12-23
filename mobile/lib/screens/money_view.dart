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
import '../motion/scenes.dart';
import '../widgets/common.dart';
import 'add_expense_sheet.dart';

/// Money for a squad (optionally one plan). The big number counts up, balance rows
/// slide in, and settling up flips to a green tick with confetti.
class MoneyView extends StatefulWidget {
  final int squadId;
  final int? planId;
  const MoneyView({super.key, required this.squadId, this.planId});
  @override
  State<MoneyView> createState() => _MoneyViewState();
}

class _MoneyViewState extends State<MoneyView> with AutomaticKeepAliveClientMixin {
  Map<String, dynamic>? _b;
  List<Map<String, dynamic>> _expenses = [];
  List<Map<String, dynamic>> _members = [];
  final _confetti = GlobalKey<BurstState>();
  final Set<String> _justSettled = {};
  StreamSubscription? _sub;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = Live.events.where((e) => e['type'] == 'money_updated' && e['squad_id'] == widget.squadId).listen((_) => _load());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final b = await Api.get('/squads/${widget.squadId}/balances');
      final e = await Api.get('/squads/${widget.squadId}/expenses', {'plan_id': widget.planId}) as List;
      final s = await Api.get('/squads/${widget.squadId}') as Map;
      if (!mounted) return;
      setState(() {
        _b = Map<String, dynamic>.from(b as Map);
        _expenses = e.map((x) => Map<String, dynamic>.from(x as Map)).toList();
        _members = (s['members'] as List).map((x) => Map<String, dynamic>.from(x as Map)).toList();
      });
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _pay(Map<String, dynamic> d) async {
    final link = d['upi_link'] as String?;
    final to = d['to'] as Map;
    if (link != null) {
      final opened = await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication).catchError((_) => false);
      if (!opened && mounted) toast(context, 'No UPI app found — pay ${to['name']} another way, then mark it paid.');
    } else {
      toast(context, "${to['name']} hasn't added a UPI ID — pay them another way, then mark it paid.");
    }
    if (!mounted) return;
    final paid = await confirm(context, 'Did you pay ${to['name']}?', 'Mark ${rupees(d['amount_paise'] as int)} as paid so everyone sees it.',
        yes: 'Yes, I paid');
    if (paid) await _settle(to['id'] as int, d['amount_paise'] as int, from: null, key: '${Session.myId}-${to['id']}');
  }

  Future<void> _received(Map<String, dynamic> d) async {
    final from = d['from'] as Map;
    if (!await confirm(context, 'Got paid by ${from['name']}?', 'Mark ${rupees(d['amount_paise'] as int)} as received.', yes: 'Received')) return;
    await _settle(Session.myId, d['amount_paise'] as int, from: from['id'] as int, key: '${from['id']}-${Session.myId}');
  }

  Future<void> _report() async {
    try {
      final bytes = await Api.download('/squads/${widget.squadId}/expenses.csv');
      await Share.shareXFiles([XFile.fromData(bytes, mimeType: 'text/csv', name: 'linkup-expenses.csv')]);
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _settle(int to, int amount, {int? from, required String key}) async {
    try {
      final r = await Api.post('/squads/${widget.squadId}/settlements', {
        'to_user_id': to,
        'amount_paise': amount,
        if (from != null) 'from_user_id': from,
      });
      Motion.thump();
      _confetti.currentState?.fire();
      setState(() {
        _justSettled.add(key);
        _b = Map<String, dynamic>.from(r as Map);
      });
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _add() async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AddExpenseSheet(squadId: widget.squadId, planId: widget.planId, members: _members),
    );
    if (added == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final b = _b;
    if (b == null) return const Center(child: CircularProgressIndicator());
    final myNet = b['my_net_paise'] as int;
    final debts = (b['debts'] as List).cast<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    final mine = debts.where((d) => (d['from'] as Map)['id'] == Session.myId || (d['to'] as Map)['id'] == Session.myId).toList();
    final others = debts.where((d) => !mine.contains(d)).toList();
    final hasUpi = (Session.me.value?['upi_id'] as String?)?.isNotEmpty == true;

    return Stack(children: [
      RefreshIndicator(
        color: C.blue,
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 110), children: [
          Burst(
            key: _confetti,
            child: _FlipIn(
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(color: C.night, borderRadius: BorderRadius.circular(18)),
                child: Stack(children: [
                  const Positioned(right: -30, top: -34, child: Opacity(opacity: .16, child: LinkUpLogo(size: 150, tile: false, animate: false))),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(myNet > 0 ? "You're owed overall" : myNet < 0 ? 'You owe overall' : "You're all settled ✨",
                        style: const TextStyle(color: C.sky, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    CountUp(
                      value: myNet.abs(),
                      format: (v) => rupees(v.round()),
                      style: TextStyle(color: myNet < 0 ? C.spark : Colors.white, fontFamily: 'Display', fontSize: 44, fontWeight: FontWeight.w800, letterSpacing: -1.5),
                    ),
                    const SizedBox(height: 14),
                    Row(children: [
                      _miniStat(rupees(b['total_paise'] as int), 'group total'),
                      const SizedBox(width: 22),
                      _miniStat(rupees(b['my_share_paise'] as int), 'your share'),
                      const SizedBox(width: 22),
                      _miniStat('${_members.length}', 'people'),
                    ]),
                  ]),
                ]),
              ),
            ),
          ),
          if (!hasUpi)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: C.sparkBg, borderRadius: BorderRadius.circular(18)),
                child: Text(tr('Tip: add your UPI ID in Edit profile so friends can pay you back in one tap.'),
                    style: TextStyle(fontSize: 13, color: Color(0xFF8A4A1F))),
              ),
            ),
          const Heading('Settle up', padding: EdgeInsets.fromLTRB(6, 22, 6, 10)),
          if (mine.isEmpty)
            Padding(padding: EdgeInsets.all(8), child: Text(tr('Nothing to settle for you 🎉'), style: TextStyle(color: C.muted)))
          else
            for (final (i, d) in mine.indexed) _debtRow(d, i),
          if (others.isNotEmpty) ...[
            const Heading('Between others', padding: EdgeInsets.fromLTRB(6, 18, 6, 10)),
            for (final d in others)
              Padding(
                padding: const EdgeInsets.only(bottom: 6, left: 6),
                child: Text('${(d['from'] as Map)['name']} → ${(d['to'] as Map)['name']}  ${rupees(d['amount_paise'] as int)}',
                    style: TextStyle(color: C.sub)),
              ),
          ],
          Heading(widget.planId == null ? 'Recent' : 'This plan',
              padding: const EdgeInsets.fromLTRB(6, 18, 0, 10),
              trailing: _expenses.isEmpty
                  ? null
                  : TextButton.icon(
                      onPressed: _report, icon: const Icon(Icons.table_view_rounded, size: 18), label: Text(tr('Expense report (Excel)')))),
          if (_expenses.isEmpty)
            const Center(child: EmptyState(scene: SceneKind.split, title: 'No expenses yet', body: 'Add the bill once. LinkUp works out who owes what.'))
          else
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(children: [
                for (final (i, e) in _expenses.indexed)
                  FadeSlideIn(
                    key: ValueKey(e['id']),
                    delay: Motion.s.stagger(i, 40),
                    from: const Offset(30, 0),
                    child: _expenseRow(e, last: i == _expenses.length - 1),
                  ),
              ]),
            ),
        ]),
      ),
      Positioned(left: 16, right: 16, bottom: 16, child: PillButton('Add expense', icon: Icons.add_rounded, onTap: _add)),
    ]);
  }

  Widget _miniStat(String v, String label) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(v, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
        Text(label, style: const TextStyle(color: Color(0xFFC9D6E8), fontSize: 12)),
      ]);

  Widget _debtRow(Map<String, dynamic> d, int i) {
    final iOwe = (d['from'] as Map)['id'] == Session.myId;
    final other = Map<String, dynamic>.from((iOwe ? d['to'] : d['from']) as Map);
    final key = '${(d['from'] as Map)['id']}-${(d['to'] as Map)['id']}';
    return FadeSlideIn(
      key: ValueKey(key),
      delay: Motion.s.stagger(i + 1, 80),
      from: const Offset(50, 0),
      child: AppCard(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        radius: 24,
        child: Row(children: [
          Avatar(other, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(iOwe ? 'You owe ${other['name']}' : '${other['name']} owes you', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(rupees(d['amount_paise'] as int),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: iOwe ? C.sparkInk : C.green)),
            ]),
          ),
          if (iOwe)
            Pressable(
              onTap: () => _pay(d),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                decoration: BoxDecoration(color: C.spark, borderRadius: BorderRadius.circular(99)),
                child: Text(tr('Pay'), style: TextStyle(fontWeight: FontWeight.w800, color: C.night)),
              ),
            )
          else
            TextButton(onPressed: () => _received(d), child: Text(tr('Mark received'), style: TextStyle(fontWeight: FontWeight.w700))),
        ]),
      ),
    );
  }

  Widget _expenseRow(Map<String, dynamic> e, {required bool last}) {
    final paidBy = e['paid_by'] as Map?;
    final mine = paidBy?['id'] == Session.myId;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: Color(0xFFEEF3FA)))),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: C.cloud, borderRadius: BorderRadius.circular(14)),
          child: Icon(Icons.receipt_long_rounded, color: C.blue, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${e['description']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('${mine ? 'You' : paidBy?['name'] ?? 'Someone'} paid · split ${(e['shares'] as List).length} ways · ${timeAgo(e['created_at'])}',
                style: TextStyle(fontSize: 12, color: C.muted)),
          ]),
        ),
        Text(rupees(e['amount_paise'] as int), style: const TextStyle(fontWeight: FontWeight.w700)),
        if (mine)
          IconButton(
            tooltip: 'Delete expense',
            icon: Icon(Icons.close_rounded, size: 18, color: C.muted),
            onPressed: () async {
              if (!await confirm(context, 'Delete "${e['description']}"?', 'Balances will update for everyone.', yes: 'Delete', danger: true)) return;
              try {
                await Api.delete('/expenses/${e['id']}');
                _load();
              } catch (err) {
                if (mounted) toast(context, err);
              }
            },
          ),
      ]),
    );
  }
}

/// The balance card flips in like a card being turned over.
class _FlipIn extends StatelessWidget {
  final Widget child;
  const _FlipIn({required this.child});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: Motion.s.d(800),
        curve: Motion.s.springy ? Curves.easeOutBack : Curves.easeOut,
        builder: (_, t, c) => Opacity(
          opacity: (1 - t).clamp(0.0, 1.0),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, .0012) // perspective
              ..rotateX(-t * .7),
            child: c,
          ),
        ),
        child: child,
      );
}

/// Money screen on its own (from a plan or a notification).
class MoneyScreen extends StatelessWidget {
  final int squadId;
  final int? planId;
  const MoneyScreen({super.key, required this.squadId, this.planId});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Container(
          decoration: BoxDecoration(gradient: C.topWash),
          child: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Row(children: [
                  RoundButton(Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.pop(context)),
                  const SizedBox(width: 12),
                  Text(planId == null ? 'Money' : 'Split costs', style: const TextStyle(fontFamily: 'Display', fontSize: 22, fontWeight: FontWeight.w800)),
                ]),
              ),
              Expanded(child: MoneyView(squadId: squadId, planId: planId)),
            ]),
          ),
        ),
      );
}
