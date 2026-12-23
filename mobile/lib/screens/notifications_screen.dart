import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/live.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import 'navigate.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<Map<String, dynamic>>? _items;
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    // New ones slide in at the top while you're looking.
    _sub = Live.events.where((e) => e['type'] == 'notification').listen((e) {
      if (mounted) setState(() => _items = [Map<String, dynamic>.from(e['notification'] as Map), ...?_items]);
      Api.post('/notifications/read-all').then((_) {
        Live.unread.value = 0;
      }).catchError((_) {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Api.get('/notifications') as List;
      if (mounted) setState(() => _items = r.map((e) => Map<String, dynamic>.from(e as Map)).toList());
      await Api.post('/notifications/read-all');
      Live.unread.value = 0;
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  static IconData _icon(String kind) => switch (kind) {
        'follow' => Icons.person_add_alt_1_rounded,
        'like' => Icons.favorite_rounded,
        'comment' => Icons.mode_comment_rounded,
        'plan_new' || 'reminder' || 'nudge' || 'poll_closing' => Icons.event_rounded,
        'expense' || 'settle' => Icons.currency_rupee_rounded,
        'dump' => Icons.photo_library_rounded,
        'message' || 'mention' => Icons.chat_bubble_rounded,
        'squad_join' => Icons.group_add_rounded,
        _ => Icons.notifications_rounded,
      };

  static Color _color(String kind) => switch (kind) {
        'like' => C.heart,
        'expense' || 'settle' => C.spark,
        'reminder' || 'poll_closing' => C.green,
        _ => C.blue,
      };

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: C.topWash),
        child: SafeArea(
          bottom: false,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(children: [
                RoundButton(Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.pop(context)),
                const SizedBox(width: 12),
                Text(tr('Notifications'), style: TextStyle(fontFamily: 'Display', fontSize: 22, fontWeight: FontWeight.w800)),
              ]),
            ),
            Expanded(
              child: items == null
                  ? ListView(padding: const EdgeInsets.all(16), children: [
                      for (var i = 0; i < 6; i++) const Padding(padding: EdgeInsets.only(bottom: 10), child: Shimmer(height: 70)),
                    ])
                  : items.isEmpty
                      ? const EmptyState(title: 'All quiet', body: 'Likes, plans, money and messages will show up here.')
                      : RefreshIndicator(
                          color: C.blue,
                          onRefresh: _load,
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(14, 6, 14, 40),
                            itemCount: items.length,
                            itemBuilder: (_, i) {
                              final n = items[i];
                              final kind = n['kind'] as String;
                              return FadeSlideIn(
                                key: ValueKey(n['id']),
                                delay: Motion.s.stagger(i, 35),
                                from: const Offset(40, 0),
                                child: Pressable(
                                  scale: .97,
                                  onTap: () => openTarget(context, Map<String, dynamic>.from(n['data'] as Map)),
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: n['read'] == true ? C.card : C.cloud,
                                      borderRadius: BorderRadius.circular(18),
                                      boxShadow: C.soft(.06),
                                    ),
                                    child: Row(children: [
                                      Container(
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(color: _color(kind).withOpacity(.12), borderRadius: BorderRadius.circular(16)),
                                        child: Icon(_icon(kind), color: _color(kind), size: 22),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                          Text(n['title'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                                          if ((n['body'] as String).isNotEmpty)
                                            Text(n['body'] as String, maxLines: 2, overflow: TextOverflow.ellipsis,
                                                style: TextStyle(color: C.muted, fontSize: 13)),
                                        ]),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(timeAgo(n['created_at']), style: TextStyle(color: C.muted, fontSize: 12)),
                                    ]),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
            ),
          ]),
        ),
      ),
    );
  }
}
