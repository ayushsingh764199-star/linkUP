import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/lang.dart';
import '../core/live_share.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import 'create_plan_sheet.dart';

const _kinds = [
  ('cafe', '☕', 'Cafés'),
  ('food', '🍜', 'Food'),
  ('movies', '🍿', 'Movies'),
  ('outdoors', '🌳', 'Outdoors'),
  ('play', '🎳', 'Play'),
  ('sights', '🏛️', 'Sights'),
];

/// Find somewhere to go and turn it into a plan. Places come from OpenStreetMap.
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});
  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  final _area = TextEditingController();
  String _kind = 'cafe';
  (double, double)? _here; // set by "Near me"
  List<Map<String, dynamic>>? _places;
  List<Map<String, dynamic>> _deals = [];
  String _title = '';
  String? _error;
  bool _busy = false;
  int _ask = 0;

  @override
  void initState() {
    super.initState();
    Api.get('/discover/deals').then((r) {
      if (mounted) setState(() => _deals = (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _area.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final area = _area.text.trim();
    if (_here == null && area.isEmpty) return;
    final mine = ++_ask; // ignore slow answers to older searches
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await Api.get('/discover/places', {
        'kind': _kind,
        if (_here != null) ...{'lat': _here!.$1, 'lon': _here!.$2} else 'area': area,
      }) as Map;
      if (!mounted || mine != _ask) return;
      setState(() {
        _title = '${(r['area'] as Map)['name']}';
        _places = (r['places'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      });
    } catch (e) {
      if (mounted && mine == _ask) setState(() => _error = '$e');
    } finally {
      if (mounted && mine == _ask) setState(() => _busy = false);
    }
  }

  Future<void> _nearMe() async {
    setState(() => _busy = true);
    try {
      final p = await LiveShare.where();
      _here = (p.latitude, p.longitude);
      _area.clear();
      await _search();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, e);
      }
    }
  }

  void _open(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final places = _places;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: C.topWash),
        child: SafeArea(
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    RoundButton(Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.pop(context)),
                    const SizedBox(width: 12),
                    Expanded(child: Text(tr('Find places'), style: const TextStyle(fontFamily: 'Display', fontSize: 24, fontWeight: FontWeight.w800))),
                  ]),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _area,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) {
                      _here = null;
                      _search();
                    },
                    decoration: InputDecoration(
                      fillColor: C.card,
                      hintText: tr('Area or city'),
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: TextButton.icon(
                        onPressed: _busy ? null : _nearMe,
                        icon: const Icon(Icons.near_me_rounded, size: 18),
                        label: Text(tr('Near me')),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 66,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 12, 8, 12), children: [
                  for (final (i, (key, emoji, label)) in _kinds.indexed)
                    PopIn(
                      delay: Motion.s.stagger(i, 45),
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Pressable(
                          onTap: () {
                            setState(() => _kind = key);
                            _search();
                          },
                          child: AnimatedContainer(
                            duration: Motion.s.d(250),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(color: _kind == key ? C.blue : C.card, borderRadius: BorderRadius.circular(99)),
                            child: Text('$emoji ${tr(label)}',
                                style: TextStyle(fontWeight: FontWeight.w700, color: _kind == key ? Colors.white : C.ink)),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
            if (_deals.isNotEmpty) SliverToBoxAdapter(child: _dealsRow()),
            if (_busy)
              const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())))
            else if (_error != null)
              SliverToBoxAdapter(child: EmptyState(title: 'Hmm…', body: _error!, action: PillButton('Try again', onTap: _search)))
            else if (places == null)
              const SliverToBoxAdapter(
                  child: EmptyState(title: 'Where are you going?', body: 'Type an area like “Bandra, Mumbai”, or tap Near me.'))
            else if (places.isEmpty)
              const SliverToBoxAdapter(child: EmptyState(title: 'Nothing found nearby', body: 'Try another area or category.'))
            else ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                  child: Text(_title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                ),
              ),
              SliverList.builder(
                itemCount: places.length,
                itemBuilder: (_, i) => FadeSlideIn(
                  key: ValueKey('$_kind$_title$i'),
                  delay: Motion.s.stagger(i < 6 ? i : 0, 50),
                  child: _place(places[i]),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: TextButton(
                    onPressed: () => _open(Uri.https('www.openstreetmap.org', '/copyright')),
                    child: Text('© OpenStreetMap contributors', style: TextStyle(color: C.muted, fontSize: 12)),
                  ),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _dealsRow() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Heading('Deals', padding: EdgeInsets.fromLTRB(20, 6, 20, 8)),
        SizedBox(
          height: 104,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 0, 8, 12), children: [
            for (final d in _deals)
              Pressable(
                onTap: '${d['link']}'.isEmpty ? null : () => _open(Uri.parse('${d['link']}')),
                child: Container(
                  width: 230,
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: C.sparkBg, borderRadius: BorderRadius.circular(18)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('🎁 ${d['title']}', maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w800, color: C.sparkInk)),
                    const SizedBox(height: 4),
                    Text([d['place'], d['details']].where((x) => '$x'.isNotEmpty).join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: C.sub)),
                  ]),
                ),
              ),
          ]),
        ),
      ]);

  Widget _place(Map<String, dynamic> p) {
    final details = [p['cuisine'], p['address']].where((x) => '$x'.isNotEmpty).join(' · ');
    return AppCard(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text('${p['name']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          const SizedBox(width: 8),
          Chip2('${p['distance_km']} km'),
        ]),
        if (details.isNotEmpty) Text(details, style: TextStyle(color: C.muted, fontSize: 13)),
        if ('${p['hours']}'.isNotEmpty) Text('🕒 ${p['hours']}', style: TextStyle(color: C.muted, fontSize: 12.5)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 44)),
            onPressed: () => showCreatePlanSheet(context, location: '${p['name']}${_title.isEmpty || _here != null ? '' : ', $_title'}'),
            icon: const Icon(Icons.event_available_rounded, size: 18),
            label: Text(tr('Plan here')),
          ),
          TextButton(
            onPressed: () => _open(Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': '${p['name']} ${p['lat']},${p['lon']}'})),
            child: Text(tr('Map')),
          ),
          if ('${p['phone']}'.isNotEmpty)
            TextButton(
              onPressed: () => _open(Uri(scheme: 'tel', path: '${p['phone']}'.split(';').first.replaceAll(' ', ''))),
              child: Text(tr('Call')),
            ),
          if ('${p['website']}'.isNotEmpty) TextButton(onPressed: () => _open(Uri.parse('${p['website']}')), child: Text(tr('Website'))),
        ]),
      ]),
    );
  }
}
