import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/lang.dart';
import '../core/session.dart';
import '../core/theme.dart';
import 'common.dart';

const _reasons = [
  ('spam', 'Spam'),
  ('harassment', 'Bullying or harassment'),
  ('nudity', 'Nudity'),
  ('violence', 'Violence'),
  ('hate', 'Hate'),
  ('scam', 'Scam or fraud'),
  ('underage', 'Someone under 18'),
  ('self_harm', 'Self-harm'),
  ('other', 'Something else'),
];

/// "What is wrong?" → sends a report. [kind]: user, post, comment, message or photo.
Future<void> reportSheet(BuildContext context, String kind, int id) async {
  final reason = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(tr('What is wrong?'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        ),
        for (final (key, label) in _reasons)
          ListTile(title: Text(tr(label)), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => Navigator.pop(ctx, key)),
      ]),
    ),
  );
  if (reason == null) return;
  try {
    await Api.post('/reports', {'kind': kind, 'target_id': id, 'reason': reason});
    if (context.mounted) toast(context, 'Reported. Thank you, we will look at it.');
  } catch (e) {
    if (context.mounted) toast(context, e);
  }
}

/// Asks, then blocks. Returns true if the person is now blocked.
Future<bool> blockUser(BuildContext context, Map<String, dynamic> user) async {
  final ok = await confirm(context, 'Block ${user['name']}?',
      "You won't see each other's posts, profile or messages, even in squads you share. They aren't told.",
      yes: 'Block', danger: true);
  if (!ok) return false;
  try {
    await Api.post('/users/${user['id']}/block');
    await Session.refreshMe();
    return true;
  } catch (e) {
    if (context.mounted) toast(context, e);
    return false;
  }
}

/// A bottom sheet with "Report" and, for people, "Block".
Future<void> reportOrBlock(BuildContext context, String kind, int id, Map<String, dynamic>? user, {VoidCallback? onBlocked}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.flag_outlined), title: Text(tr('Report')), onTap: () => Navigator.pop(ctx, 'report')),
        if (user != null)
          ListTile(
            leading: Icon(Icons.block_rounded, color: C.err),
            title: Text('${tr('Block')} · ${user['name']}', style: TextStyle(color: C.err)),
            onTap: () => Navigator.pop(ctx, 'block'),
          ),
      ]),
    ),
  );
  if (!context.mounted) return;
  if (choice == 'report') await reportSheet(context, kind, id);
  if (choice == 'block' && await blockUser(context, user!)) onBlocked?.call();
}
