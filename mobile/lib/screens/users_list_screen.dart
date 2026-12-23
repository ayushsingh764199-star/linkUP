import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/session.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import 'profile_screen.dart';

/// A list of people with Follow buttons (followers, following, search results).
class UserRow extends StatefulWidget {
  final Map<String, dynamic> user;
  const UserRow(this.user, {super.key});
  @override
  State<UserRow> createState() => _UserRowState();
}

class _UserRowState extends State<UserRow> {
  late Map<String, dynamic> u = widget.user;

  Future<void> _toggle() async {
    final following = u['is_following'] == true;
    setState(() => u = {...u, 'is_following': !following});
    try {
      following ? await Api.delete('/users/${u['id']}/follow') : await Api.post('/users/${u['id']}/follow');
    } catch (e) {
      setState(() => u = {...u, 'is_following': following});
      if (mounted) toast(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final following = u['is_following'] == true;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: Avatar(u, size: 46),
      title: Text(u['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('@${u['username']}', style: TextStyle(color: C.muted)),
      onTap: () => push(context, ProfileScreen(username: u['username'] as String)),
      trailing: u['id'] == Session.myId
          ? null
          : Pressable(
              onTap: _toggle,
              child: AnimatedContainer(
                duration: Motion.s.d(250),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                decoration: BoxDecoration(
                  color: following ? C.cloud : C.blue,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(following ? 'Following' : 'Follow',
                    style: TextStyle(color: following ? C.blue : Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
              ),
            ),
    );
  }
}

class UsersListScreen extends StatefulWidget {
  final String title;
  final String path;
  const UsersListScreen({super.key, required this.title, required this.path});
  @override
  State<UsersListScreen> createState() => _UsersListScreenState();
}

class _UsersListScreenState extends State<UsersListScreen> {
  List<Map<String, dynamic>>? _users;

  @override
  void initState() {
    super.initState();
    Api.get(widget.path).then((r) {
      if (mounted) setState(() => _users = (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
    }).catchError((Object e) {
      if (mounted) toast(context, e);
    });
  }

  @override
  Widget build(BuildContext context) {
    final users = _users;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800)), backgroundColor: C.bg),
      body: users == null
          ? const Center(child: CircularProgressIndicator())
          : users.isEmpty
              ? Center(child: Text(tr('Nobody here yet'), style: TextStyle(color: C.muted)))
              : ListView.builder(
                  itemCount: users.length,
                  itemBuilder: (_, i) => FadeSlideIn(
                    delay: Motion.s.stagger(i, 40),
                    from: const Offset(30, 0),
                    child: UserRow(users[i]),
                  ),
                ),
    );
  }
}
