import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/lang.dart';
import '../core/live.dart';
import '../core/live_share.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import 'common.dart';

/// "Who is where": live positions of squad members around the time of a plan.
/// Only shows up from 2 hours before the plan until 12 hours after it starts.
class LocationCard extends StatefulWidget {
  final Map<String, dynamic> plan;
  const LocationCard({super.key, required this.plan});
  @override
  State<LocationCard> createState() => _LocationCardState();
}

class _LocationCardState extends State<LocationCard> {
  List<Map<String, dynamic>> _people = [];
  bool _open = false, _busy = false;
  StreamSubscription? _sub;
  Timer? _tick;

  int get _planId => widget.plan['id'] as int;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = Live.events.where((e) => e['type'] == 'location_updated' && e['plan_id'] == _planId).listen((_) => _load());
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => _load()); // old positions fade away
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Api.get('/plans/$_planId/locations') as Map;
      if (!mounted) return;
      setState(() {
        _open = r['open'] == true;
        _people = (r['people'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      });
    } catch (_) {}
  }

  Future<void> _toggle(bool sharing) async {
    setState(() => _busy = true);
    try {
      sharing ? await LiveShare.stop() : await LiveShare.start(_planId);
      await _load();
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_open) return const SizedBox.shrink();
    return FadeSlideIn(
      child: ValueListenableBuilder<int?>(
        valueListenable: LiveShare.planId,
        builder: (_, on, __) {
          final sharing = on == _planId;
          return AppCard(
            margin: const EdgeInsets.only(top: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Who is where'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(tr('Only this squad can see it, only during this plan. Keep the app open while you share.'),
                  style: TextStyle(color: C.muted, fontSize: 12.5, height: 1.4)),
              const SizedBox(height: 8),
              if (_people.isEmpty)
                Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(tr('Nobody is sharing yet'), style: TextStyle(color: C.muted))),
              for (final p in _people)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Avatar(Map<String, dynamic>.from(p['user'] as Map), size: 40, ring: true),
                  title: Text((p['user'] as Map)['id'] == Session.myId ? tr('Me') : '${(p['user'] as Map)['name']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(timeAgo(p['updated_at'])),
                  trailing: TextButton.icon(
                    onPressed: () => launchUrl(
                        Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': '${p['lat']},${p['lon']}'}),
                        mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: Text(tr('Map')),
                  ),
                ),
              const SizedBox(height: 8),
              PillButton(sharing ? 'Stop sharing' : 'Share my location',
                  dark: sharing, busy: _busy, icon: sharing ? Icons.location_off_rounded : Icons.my_location_rounded, onTap: () => _toggle(sharing)),
            ]),
          );
        },
      ),
    );
  }
}
