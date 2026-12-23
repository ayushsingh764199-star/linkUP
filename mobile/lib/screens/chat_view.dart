import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api.dart';
import '../core/live.dart';
import '../core/session.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/extras.dart';
import '../motion/motion.dart';
import '../motion/scenes.dart';
import '../widgets/common.dart';
import '../widgets/report.dart';
import 'photo_viewer.dart';

/// Squad chat. Live over the WebSocket: new bubbles scale up from the sender's side,
/// typing dots bounce, reactions pop, "Seen by" updates as friends read.
class ChatView extends StatefulWidget {
  final Map<String, dynamic> squad;
  const ChatView({super.key, required this.squad});
  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> with AutomaticKeepAliveClientMixin {
  final List<Map<String, dynamic>> _msgs = [];
  List<Map<String, dynamic>> _pinned = [];
  Map<String, dynamic> _readUpTo = {};
  final Set<int> _fresh = {}; // ids that arrived live → animate them
  final Map<int, (Map<String, dynamic>, Timer)> _typing = {};
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _rain = GlobalKey<EmojiRainState>();
  Map<String, dynamic>? _replyTo;
  bool _loading = true, _loadingOlder = false, _noMore = false, _sending = false;
  StreamSubscription? _sub;

  int get _squadId => widget.squad['id'] as int;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = Live.events.listen(_onEvent);
    _scroll.addListener(() {
      // reversed list: "max extent" is the top = older messages
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _older();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final t in _typing.values) {
      t.$2.cancel();
    }
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = Map<String, dynamic>.from(await Api.get('/squads/$_squadId/messages') as Map);
      if (!mounted) return;
      setState(() {
        _msgs
          ..clear()
          ..addAll((r['messages'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
        _pinned = (r['pinned'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _readUpTo = Map<String, dynamic>.from(r['read_up_to'] as Map);
        _loading = false;
        _noMore = _msgs.length < 40;
      });
      _markRead();
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _older() async {
    if (_loadingOlder || _noMore || _msgs.isEmpty) return;
    _loadingOlder = true;
    try {
      final r = await Api.get('/squads/$_squadId/messages', {'before_id': _msgs.first['id']}) as Map;
      final older = (r['messages'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      if (mounted) {
        setState(() {
          _msgs.insertAll(0, older);
          _noMore = older.length < 40;
        });
      }
    } catch (_) {
    } finally {
      _loadingOlder = false;
    }
  }

  void _markRead() {
    if (_msgs.isEmpty) return;
    Api.post('/squads/$_squadId/read', {'message_id': _msgs.last['id']}).catchError((_) => null);
  }

  void _onEvent(Map<String, dynamic> e) {
    if (!mounted) return;
    switch (e['type']) {
      case 'message':
        final m = Map<String, dynamic>.from(e['message'] as Map);
        if (m['squad_id'] != _squadId || _msgs.any((x) => x['id'] == m['id'])) return;
        final userId = (m['user'] as Map)['id'] as int;
        if (Session.hidden.contains(userId)) return;
        setState(() {
          _msgs.add(m);
          _fresh.add(m['id'] as int);
          _typing.remove(userId)?.$2.cancel();
        });
        if (userId != Session.myId) {
          _markRead();
          _rainFor(m);
        }
      case 'message_updated':
        final m = Map<String, dynamic>.from(e['message'] as Map);
        if (m['squad_id'] != _squadId) return;
        setState(() {
          final i = _msgs.indexWhere((x) => x['id'] == m['id']);
          if (i >= 0) {
            // A new reaction floats up for everyone who has the chat open.
            final before = _msgs[i]['reactions'] as Map, after = m['reactions'] as Map;
            for (final e in after.entries) {
              if ((e.value as List).length > ((before[e.key] as List?)?.length ?? 0)) _rain.currentState?.fire('${e.key}');
            }
            _msgs[i] = m;
          }
          _pinned.removeWhere((x) => x['id'] == m['id']);
          if (m['pinned'] == true) _pinned.insert(0, m);
        });
      case 'typing':
        if (e['squad_id'] != _squadId) return;
        final u = Map<String, dynamic>.from(e['user'] as Map);
        final id = u['id'] as int;
        _typing[id]?.$2.cancel();
        setState(() => _typing[id] = (u, Timer(const Duration(seconds: 4), () {
              if (mounted) setState(() => _typing.remove(id));
            })));
      case 'read':
        if (e['squad_id'] != _squadId) return;
        setState(() => _readUpTo['${e['user_id']}'] = e['message_id']);
    }
  }

  /// A message that is only an emoji sends a shower of it up the screen.
  void _rainFor(Map<String, dynamic> m) {
    final e = onlyEmoji('${m['text']}');
    if (e != null) _rain.currentState?.fire(e);
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _sending) return;
    _sending = true;
    final reply = _replyTo;
    _text.clear();
    setState(() => _replyTo = null);
    try {
      final m = await Api.post('/squads/$_squadId/messages', {'text': t, if (reply != null) 'reply_to_id': reply['id']});
      final msg = Map<String, dynamic>.from(m as Map);
      _rainFor(msg);
      if (!_msgs.any((x) => x['id'] == msg['id'])) {
        setState(() {
          _msgs.add(msg);
          _fresh.add(msg['id'] as int);
        });
      }
    } catch (e) {
      _text.text = t;
      if (mounted) toast(context, e);
    } finally {
      _sending = false;
    }
  }

  Future<void> _sendPhoto() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2000, imageQuality: 88);
    if (f == null) return;
    try {
      await Api.upload('/squads/$_squadId/messages/photo', [f], field: 'file', fields: {'text': _text.text.trim()});
      _text.clear();
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  void _actions(Map<String, dynamic> m) {
    final mine = (m['user'] as Map)['id'] == Session.myId;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              for (final (i, emoji) in ['❤️', '😂', '🔥', '😮', '😭', '👍'].indexed)
                PopIn(
                  delay: Motion.s.stagger(i, 30),
                  child: Pressable(
                    onTap: () {
                      Navigator.pop(ctx);
                      Api.post('/messages/${m['id']}/react', {'emoji': emoji}).catchError((_) => null);
                    },
                    child: Text(emoji, style: const TextStyle(fontSize: 30)),
                  ),
                ),
            ]),
          ),
          ListTile(leading: const Icon(Icons.reply_rounded), title: Text(tr('Reply')), onTap: () {
            Navigator.pop(ctx);
            setState(() => _replyTo = m);
          }),
          ListTile(
            leading: const Icon(Icons.push_pin_outlined),
            title: Text(tr(m['pinned'] == true ? 'Unpin' : 'Pin for everyone')),
            onTap: () {
              Navigator.pop(ctx);
              Api.post('/messages/${m['id']}/pin').catchError((_) => null);
            },
          ),
          if ((m['text'] as String).isNotEmpty)
            ListTile(leading: const Icon(Icons.copy_rounded), title: Text(tr('Copy')), onTap: () {
              Clipboard.setData(ClipboardData(text: m['text'] as String));
              Navigator.pop(ctx);
            }),
          if (mine)
            ListTile(
              leading: const Icon(Icons.undo_rounded, color: C.heart),
              title: Text(tr('Unsend'), style: TextStyle(color: C.heart)),
              onTap: () {
                Navigator.pop(ctx);
                Api.delete('/messages/${m['id']}').catchError((_) => null);
              },
            ),
          if (!mine)
            ListTile(leading: const Icon(Icons.flag_outlined), title: Text(tr('Report')), onTap: () {
              Navigator.pop(ctx);
              reportSheet(context, 'message', m['id'] as int);
            }),
        ]),
      ),
    );
  }

  /// Names of members (not me) who have read up to this message.
  List<String> _seenBy(Map<String, dynamic> m) {
    final members = {for (final u in (widget.squad['members'] as List).cast<Map>()) u['id']: u['name']};
    return [
      for (final e in _readUpTo.entries)
        if (int.tryParse(e.key) != Session.myId && (e.value as int) >= (m['id'] as int) && members[int.tryParse(e.key)] != null)
          '${members[int.tryParse(e.key)]}'
    ];
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final lastMine = _msgs.lastWhere((m) => (m['user'] as Map)['id'] == Session.myId, orElse: () => const {});
    return Stack(children: [
      _body(lastMine),
      Positioned.fill(child: EmojiRain(key: _rain)),
    ]);
  }

  Widget _body(Map<String, dynamic> lastMine) {
    return Column(children: [
      if (_pinned.isNotEmpty)
        FadeSlideIn(
          from: const Offset(0, -12),
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18), boxShadow: C.soft(.06)),
            child: Row(children: [
              Icon(Icons.push_pin_rounded, size: 16, color: C.blue),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${(_pinned.first['user'] as Map)['name']}: ${_pinned.first['text']}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _msgs.isEmpty
                ? const EmptyState(scene: SceneKind.chat, title: 'Say hi 👋', body: 'Messages here go to everyone in the squad. Tag someone with @username.')
                : ListView.builder(
                    controller: _scroll,
                    reverse: true, // newest at the bottom, list grows upwards
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    itemCount: _msgs.length,
                    itemBuilder: (_, rev) {
                      final i = _msgs.length - 1 - rev;
                      final m = _msgs[i];
                      final prev = i > 0 ? _msgs[i - 1] : null;
                      final sameAuthor = prev != null && (prev['user'] as Map)['id'] == (m['user'] as Map)['id'];
                      return _Bubble(
                        key: ValueKey(m['id']),
                        m: m,
                        showName: !sameAuthor,
                        animate: _fresh.contains(m['id']) || rev < 6,
                        delay: _fresh.contains(m['id']) ? Duration.zero : Motion.s.stagger(rev, 30),
                        seenBy: identical(m, lastMine) ? _seenBy(m) : const [],
                        onLongPress: () => _actions(m),
                        onSwipeReply: () => setState(() => _replyTo = m),
                      );
                    },
                  ),
      ),
      AnimatedSize(
        duration: Motion.s.d(220),
        child: _typing.isEmpty
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 6),
                child: Row(children: [
                  const TypingDots(),
                  const SizedBox(width: 8),
                  Text('${_typing.values.map((t) => t.$1['name']).join(', ')} typing…',
                      style: TextStyle(color: C.muted, fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              ),
      ),
      if (_replyTo != null)
        FadeSlideIn(
          from: const Offset(0, 16),
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
            decoration: BoxDecoration(color: C.cloud, borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Icon(Icons.reply_rounded, size: 18, color: C.blue),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Replying to ${(_replyTo!['user'] as Map)['name']}: ${_replyTo!['text']}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              ),
              IconButton(tooltip: 'Cancel reply', icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => setState(() => _replyTo = null)),
            ]),
          ),
        ),
      SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18), boxShadow: C.soft(.16)),
          child: Row(children: [
            Pressable(
              onTap: _sendPhoto,
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: C.cloud, shape: BoxShape.circle),
                child: Icon(Icons.add_photo_alternate_rounded, color: C.blue),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: _text,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.send,
                onChanged: (_) => Live.typing(_squadId),
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: tr('Message the squad…'),
                  filled: false,
                  border: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                ),
              ),
            ),
            Pressable(
              onTap: _send,
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: C.blue, shape: BoxShape.circle),
                child: const Icon(Icons.send_rounded, color: Colors.white, size: 20),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _Bubble extends StatefulWidget {
  final Map<String, dynamic> m;
  final bool showName, animate;
  final Duration delay;
  final List<String> seenBy;
  final VoidCallback onLongPress, onSwipeReply;
  const _Bubble({super.key, required this.m, required this.showName, required this.animate, required this.delay,
      required this.seenBy, required this.onLongPress, required this.onSwipeReply});
  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.s.d(420));
  double _dx = 0; // swipe right to reply

  @override
  void initState() {
    super.initState();
    if (!widget.animate || _c.duration == Duration.zero) {
      _c.value = 1;
    } else {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Makes @mentions blue and bold.
  TextSpan _rich(String text, Color base) {
    final spans = <TextSpan>[];
    final re = RegExp(r'@[a-z0-9._]{3,30}');
    var last = 0;
    for (final match in re.allMatches(text)) {
      if (match.start > last) spans.add(TextSpan(text: text.substring(last, match.start)));
      spans.add(TextSpan(text: match.group(0), style: TextStyle(fontWeight: FontWeight.w800, color: base == Colors.white ? Colors.white : C.blue)));
      last = match.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return TextSpan(style: TextStyle(color: base, fontSize: 14.5, height: 1.4), children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final user = Map<String, dynamic>.from(m['user'] as Map);
    final mine = user['id'] == Session.myId;
    final reactions = Map<String, dynamic>.from(m['reactions'] as Map);
    final reply = m['reply_to'] as Map?;
    final r = const Radius.circular(22);
    final tail = const Radius.circular(6);

    final bubble = Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .72),
      padding: m['image'] != null ? const EdgeInsets.all(4) : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: mine ? C.blue : C.card,
        borderRadius: BorderRadius.only(topLeft: r, topRight: r, bottomLeft: mine ? r : tail, bottomRight: mine ? tail : r),
        boxShadow: mine ? null : C.soft(.05),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (reply != null)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: mine ? Colors.white24 : C.cloud, borderRadius: BorderRadius.circular(12)),
            child: Text('${reply['user']}: ${reply['text']}', maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: mine ? Colors.white : C.sub)),
          ),
        if (m['image'] != null)
          GestureDetector(
            onTap: () => Navigator.of(context).push(fadeRoute(PhotoViewer(
                items: [{'url': m['image'], 'thumb': m['image'], 'kind': 'photo'}], heroPrefix: 'msg${m['id']}'))),
            child: Hero(
              tag: 'msg${m['id']}-0',
              child: ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(width: 220, height: 220, child: NetImage(m['image'] as String?))),
            ),
          ),
        if ((m['text'] as String).isNotEmpty)
          Padding(
            padding: m['image'] != null ? const EdgeInsets.fromLTRB(10, 8, 10, 6) : EdgeInsets.zero,
            child: Text.rich(_rich(m['text'] as String, mine ? Colors.white : C.ink)),
          ),
      ]),
    );

    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final t = Motion.s.springy ? Curves.easeOutBack.transform(_c.value) : _c.value;
        return Opacity(
          opacity: _c.value,
          child: Transform.scale(
            scale: .7 + .3 * t,
            alignment: mine ? Alignment.bottomRight : Alignment.bottomLeft, // grows from the sender's side
            child: child,
          ),
        );
      },
      child: GestureDetector(
        onLongPress: () {
          Motion.thump();
          widget.onLongPress();
        },
        onDoubleTap: () => Api.post('/messages/${m['id']}/react', {'emoji': '❤️'}).catchError((_) => null),
        onHorizontalDragUpdate: (d) => setState(() => _dx = (_dx + d.delta.dx).clamp(0.0, 70.0)),
        onHorizontalDragEnd: (_) {
          if (_dx > 55) {
            Motion.tick();
            widget.onSwipeReply();
          }
          setState(() => _dx = 0);
        },
        child: AnimatedContainer(
          duration: _dx == 0 ? Motion.s.d(250) : Duration.zero,
          transform: Matrix4.translationValues(_dx, 0, 0),
          padding: EdgeInsets.only(top: widget.showName ? 10 : 3),
          child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
            if (widget.showName && !mine)
              Padding(
                padding: const EdgeInsets.only(left: 42, bottom: 3),
                child: Text(user['name'] as String, style: TextStyle(fontSize: 12, color: C.muted, fontWeight: FontWeight.w600)),
              ),
            Row(
              mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (!mine) ...[
                  widget.showName ? Avatar(user, size: 32) : const SizedBox(width: 32),
                  const SizedBox(width: 8),
                ],
                Flexible(child: bubble),
              ],
            ),
            if (reactions.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: 3, left: mine ? 0 : 40),
                child: Wrap(spacing: 4, children: [
                  for (final e in reactions.entries)
                    PopIn(
                      key: ValueKey('${e.key}${(e.value as List).length}'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: (e.value as List).contains(Session.myId) ? C.cloud : C.card,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: C.line),
                        ),
                        child: Text('${e.key} ${(e.value as List).length}', style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                ]),
              ),
            if (widget.seenBy.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text('Seen by ${widget.seenBy.join(', ')}', style: TextStyle(fontSize: 11, color: C.muted)),
              ),
          ]),
        ),
      ),
    );
  }
}
