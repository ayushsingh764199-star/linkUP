import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import '../widgets/report.dart';

/// Comments slide up from the bottom. Returns the new comment count.
Future<int?> showCommentsSheet(BuildContext context, int postId) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CommentsSheet(postId: postId),
  );
}

class _CommentsSheet extends StatefulWidget {
  final int postId;
  const _CommentsSheet({required this.postId});
  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  List<Map<String, dynamic>>? _items;
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Api.get('/posts/${widget.postId}/comments') as List;
      if (mounted) setState(() => _items = r.map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    setState(() => _sending = true);
    try {
      final c = await Api.post('/posts/${widget.postId}/comments', {'text': t});
      _text.clear();
      setState(() => _items = [...?_items, Map<String, dynamic>.from(c as Map)]);
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> c) async {
    try {
      await Api.delete('/comments/${c['id']}');
      setState(() => _items!.remove(c));
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(items?.length);
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .7,
          child: Column(children: [
            Text(tr('Comments'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Expanded(
              child: items == null
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                      ? Center(child: Text(tr('No comments yet. Say something nice ✨'), style: TextStyle(color: C.muted)))
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: items.length,
                          itemBuilder: (_, i) {
                            final c = items[i];
                            return FadeSlideIn(
                              key: ValueKey(c['id']),
                              delay: Motion.s.stagger(i, 35),
                              from: const Offset(0, 14),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Avatar(Map<String, dynamic>.from(c['user'] as Map), size: 34),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text.rich(TextSpan(children: [
                                        TextSpan(text: '${(c['user'] as Map)['username']}  ', style: const TextStyle(fontWeight: FontWeight.w700)),
                                        TextSpan(text: timeAgo(c['created_at']), style: TextStyle(color: C.muted, fontSize: 12)),
                                      ])),
                                      const SizedBox(height: 2),
                                      Text(c['text'] as String, style: const TextStyle(height: 1.4)),
                                    ]),
                                  ),
                                  if (c['is_mine'] == true)
                                    IconButton(
                                      tooltip: 'Delete comment',
                                      icon: Icon(Icons.close_rounded, size: 18, color: C.muted),
                                      onPressed: () => _delete(c),
                                    )
                                  else
                                    IconButton(
                                      tooltip: tr('Report'),
                                      icon: Icon(Icons.flag_outlined, size: 18, color: C.muted),
                                      onPressed: () => reportSheet(context, 'comment', c['id'] as int),
                                    ),
                                ]),
                              ),
                            );
                          },
                        ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      maxLength: 500,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(hintText: tr('Add a comment…'), counterText: ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  RoundButton(_sending ? Icons.hourglass_top_rounded : Icons.send_rounded,
                      tooltip: 'Send', dark: true, onTap: _sending ? null : _send),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
