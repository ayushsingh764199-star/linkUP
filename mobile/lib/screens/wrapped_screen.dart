import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:share_plus/share_plus.dart' show Share;

import '../core/api.dart';
import '../core/format.dart';
import '../core/lang.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';

/// Squad Wrapped: the year as swipeable cards. The share button turns the card you're on
/// into a picture for Instagram stories or WhatsApp.
class WrappedScreen extends StatefulWidget {
  final int squadId;
  const WrappedScreen({super.key, required this.squadId});
  @override
  State<WrappedScreen> createState() => _WrappedScreenState();
}

class _WrappedScreenState extends State<WrappedScreen> {
  Map<String, dynamic>? _w;
  String? _error;
  int _year = DateTime.now().year;
  int _page = 0;
  bool _sharing = false;
  final _pages = PageController();
  final _shot = GlobalKey();

  // (background, text) for each card: flat, loud blocks of colour.
  static const _colors = [
    (Color(0xFF2446E8), Color(0xFFFFFFFF)),
    (Color(0xFFD5F25C), Color(0xFF111216)),
    (Color(0xFFFF6A3D), Color(0xFF111216)),
    (Color(0xFF111216), Color(0xFFD5F25C)),
    (Color(0xFFFFC2D9), Color(0xFF111216)),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final w = await Api.get('/squads/${widget.squadId}/wrapped', {'year': _year}) as Map;
      if (!mounted) return;
      setState(() {
        _w = Map<String, dynamic>.from(w);
        _error = null;
        _page = 0;
      });
      if (_pages.hasClients) _pages.jumpToPage(0);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _share() async {
    setState(() => _sharing = true);
    try {
      final box = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = XFile.fromData(bytes!.buffer.asUint8List(), mimeType: 'image/png', name: 'squad-wrapped-$_year.png');
      await Share.shareXFiles([file], text: 'Our $_year on LinkUp');
    } catch (_) {
      if (mounted) toast(context, "Couldn't share the picture. Take a screenshot instead.");
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  static const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  List<(String, String, String)> _cards(Map<String, dynamic> w) {
    String who(String key) => ((w[key] as Map)['user'] as Map)['name'] as String;
    int n(String key) => (w[key] as Map)['count'] as int;
    final squad = w['squad'] as Map;
    if (w['hangouts'] == 0 && w['messages'] == 0 && w['photos'] == 0) {
      return [('${squad['emoji']}', '$_year', 'A quiet year for ${squad['name']}. Next year is yours.')];
    }
    return [
      ('${squad['emoji']}', '${squad['name']}', '$_year, wrapped'),
      ('🤝', '${w['hangouts']}', w['hangouts'] == 1 ? 'time you met up' : 'times you met up'),
      if (w['busiest_month'] != null) ('📅', _months[(w['busiest_month'] as int) - 1], 'was your busiest month'),
      if ((w['longest_streak'] as int) > 1) ('🔥', '${w['longest_streak']} weeks', 'was your longest streak'),
      if (w['top_planner'] != null) ('🗺️', who('top_planner'), 'made ${n('top_planner')} of the plans'),
      if (w['top_showed_up'] != null) ('💪', who('top_showed_up'), 'showed up ${n('top_showed_up')} times'),
      if (w['photos'] != 0) ('📸', '${w['photos']}', 'photos and videos in the dump'),
      if (w['spent_paise'] != 0) ('💸', rupees(w['spent_paise'] as int), 'spent together'),
      if (w['messages'] != 0) ('💬', '${w['messages']}', 'messages${w['top_chat'] != null ? ', most of them from ${who('top_chat')}' : ''}'),
      if (w['top_emoji'] != null) ('${w['top_emoji']}', 'Your emoji', 'the reaction you used most'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final w = _w;
    if (w == null) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Squad Wrapped'))),
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : EmptyState(title: 'Hmm, no connection', body: _error!, action: PillButton('Try again', onTap: _load)),
        ),
      );
    }
    final cards = _cards(w);
    final pictures = (w['pictures'] as List).cast<String>();
    final (back, ink) = _colors[_page % _colors.length];
    final (emoji, big, small) = cards[_page.clamp(0, cards.length - 1)];
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        // Only the card on screen is inside the RepaintBoundary, so that's what gets shared.
        RepaintBoundary(
          key: _shot,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            color: back,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 80, 28, 110),
                child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$_year', style: TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 16)),
                  // On short or sideways phones the whole card shrinks to fit.
                  Expanded(
                    child: LayoutBuilder(
                      builder: (_, box) => FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomLeft,
                        child: SizedBox(
                          width: box.maxWidth,
                          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  PopIn(key: ValueKey('e$_page$_year'), child: Text(emoji, style: const TextStyle(fontSize: 72))),
                  const SizedBox(height: 18),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(big, style: TextStyle(fontFamily: 'Display', color: ink, fontSize: 104, fontWeight: FontWeight.w800, height: .95, letterSpacing: -4)),
                  ),
                  const SizedBox(height: 10),
                  Text(small, style: TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.w600, height: 1.25, letterSpacing: -.3)),
                  if (_page == 0 && pictures.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final p in pictures)
                        ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(width: 92, height: 92, child: NetImage(p))),
                    ]),
                  ],
                          ]),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 26),
                  Text('linkup', style: TextStyle(fontFamily: 'Display', color: ink, fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -.4)),
                ]),
              ),
            ),
          ),
        ),
        PageView.builder(
          controller: _pages,
          itemCount: cards.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (_, __) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            // Like stories: tap the right side for next, the left side for back.
            onTapUp: (d) {
              final next = _page + (d.globalPosition.dx > MediaQuery.sizeOf(context).width * .35 ? 1 : -1);
              if (next >= 0 && next < cards.length) {
                _pages.animateToPage(next, duration: Motion.s.d(300), curve: Curves.easeOutCubic);
              }
            },
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Row(children: [
                RoundButton(Icons.close_rounded, tooltip: 'Back', onTap: () => Navigator.pop(context)),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _year--;
                      _w = null;
                    });
                    _load();
                  },
                  child: Text('← ${_year - 1}', style: TextStyle(color: ink, fontWeight: FontWeight.w700)),
                ),
                if (_year < DateTime.now().year)
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _year++;
                        _w = null;
                      });
                      _load();
                    },
                    child: Text('${_year + 1} →', style: TextStyle(color: ink, fontWeight: FontWeight.w700)),
                  ),
              ]),
              const Spacer(),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < cards.length; i++)
                  Container(
                    width: i == _page ? 22 : 8,
                    height: 8,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(color: i == _page ? ink : ink.withOpacity(.3), borderRadius: BorderRadius.circular(4)),
                  ),
              ]),
              const SizedBox(height: 14),
              SizedBox(width: double.infinity, child: PillButton('Share', dark: true, icon: Icons.ios_share_rounded, busy: _sharing, onTap: _share)),
            ]),
          ),
        ),
      ]),
    );
  }
}
