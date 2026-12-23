import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/lang.dart';
import '../core/prefs.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import 'edit_profile_screen.dart';
import 'intro_screen.dart';
import 'two_step_screen.dart';

/// Look, language, notification choices, safety, LinkUp+, feedback and legal pages.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with WidgetsBindingObserver {
  bool _waitingForPayment = false;

  Map<String, dynamic> get _me => Session.me.value ?? {};
  Map<String, dynamic> get _plus => Map<String, dynamic>.from(Session.config.value['plus'] as Map? ?? {});

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Session.refreshConfig();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waitingForPayment) _checkPayment(); // back from the payment page
  }

  Future<void> _mute(String group, bool on) async {
    final muted = (_me['muted'] as List? ?? []).cast<String>().toSet();
    on ? muted.remove(group) : muted.add(group);
    try {
      await Api.put('/notifications/prefs', {'muted': muted.toList()});
      await Session.refreshMe();
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _buy() async {
    try {
      final r = await Api.post('/plus/checkout') as Map;
      _waitingForPayment = true;
      await launchUrl(Uri.parse('${r['url']}'), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _checkPayment() async {
    try {
      final r = await Api.post('/plus/check') as Map;
      await Session.refreshConfig();
      if (r['active'] == true) {
        _waitingForPayment = false;
        if (mounted) toast(context, 'LinkUp+ is on. Thank you! 🎉');
      }
    } catch (_) {}
  }

  Future<void> _feedback() async {
    final t = await askText(context, 'Send feedback', hint: 'What should we fix or add?', ok: 'Send');
    if (t == null || t.trim().isEmpty) return;
    try {
      await Api.post('/feedback', {'text': t.trim()});
      if (mounted) toast(context, 'Thanks! We read every message.');
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _password() async {
    final old = await askText(context, 'Your password now', obscure: true, ok: 'Continue');
    if (old == null || old.isEmpty || !mounted) return;
    final fresh = await askText(context, 'New password (8+ characters)', obscure: true, ok: 'Change password');
    if (fresh == null || fresh.isEmpty) return;
    try {
      final r = await Api.post('/auth/password', {'current': old, 'new': fresh});
      await Session.loggedIn(Map<String, dynamic>.from(r as Map));
      if (mounted) toast(context, 'Password changed. Other devices are logged out.');
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _logoutOthers() async {
    if (!await confirm(context, 'Log out on other devices?', 'You stay logged in here. Everywhere else has to log in again.', yes: 'Log out')) return;
    try {
      final r = await Api.post('/auth/logout-others');
      await Session.loggedIn(Map<String, dynamic>.from(r as Map));
      if (mounted) toast(context, 'Done. Only this device is logged in now.');
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  void _page(String path) => launchUrl(Uri.parse('${Api.base}$path'), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.tint,
      appBar: AppBar(backgroundColor: C.tint, title: Text(tr('Settings'), style: const TextStyle(fontWeight: FontWeight.w800))),
      body: ListenableBuilder(
        listenable: Listenable.merge([Session.me, Session.config, Prefs.version]),
        builder: (_, __) {
          final muted = (_me['muted'] as List? ?? []).cast<String>();
          final plus = _plus;
          final plusOn = plus['active'] != false;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                leading: Avatar(_me, size: 46),
                title: Text('${_me['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(tr('Edit profile')),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => push(context, const EditProfileScreen()),
              ),
            ),
            if (plus['billing_on'] == true) ...[const SizedBox(height: 12), _plusCard(plus)],
            const Heading('Look', padding: EdgeInsets.fromLTRB(8, 24, 8, 8)),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (key, label) in const [('system', 'Same as phone'), ('light', 'Light'), ('dark', 'Dark')])
                    Choice(tr(label), selected: Prefs.mode == key, onTap: () => Prefs.set(theme: key)),
                ]),
                const SizedBox(height: 16),
                Text('${tr('Colour')}${plusOn ? '' : ' · LinkUp+'}', style: TextStyle(color: C.muted, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                ColorDots(
                  selected: Prefs.accent,
                  onPick: (name) => plusOn || name == 'blue' ? Prefs.set(color: name) : toast(context, 'Colours are part of LinkUp+'),
                ),
              ]),
            ),
            const Heading('Language', padding: EdgeInsets.fromLTRB(8, 24, 8, 8)),
            AppCard(
              child: Wrap(spacing: 8, children: [
                for (final (key, label) in const [('en', 'English'), ('hi', 'हिन्दी')])
                  Choice(label, selected: Prefs.lang == key, onTap: () => Prefs.set(language: key)),
              ]),
            ),
            const Heading('Notifications', padding: EdgeInsets.fromLTRB(8, 24, 8, 8)),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(children: [
                for (final (key, label) in const [
                  ('chat', 'Chat messages'),
                  ('plans', 'Plans and reminders'),
                  ('money', 'Money and payments'),
                  ('social', 'Likes, comments, follows'),
                  ('summary', 'Weekly summary'),
                ])
                  SwitchListTile(title: Text(tr(label)), value: !muted.contains(key), onChanged: (v) => _mute(key, v)),
              ]),
            ),
            const Heading('Safety', padding: EdgeInsets.fromLTRB(8, 24, 8, 8)),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(children: [
                _row(Icons.verified_user_outlined, 'Two-step login', trailing: tr(_me['two_step'] == true ? 'On' : 'Off'),
                    onTap: () => push(context, const TwoStepScreen())),
                _row(Icons.password_rounded, 'Change password', onTap: _password),
                _row(Icons.devices_other_rounded, 'Log out on other devices', onTap: _logoutOthers),
                _row(Icons.block_rounded, 'Blocked people', onTap: () => push(context, const BlockedScreen())),
              ]),
            ),
            const Heading('About', padding: EdgeInsets.fromLTRB(8, 24, 8, 8)),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(children: [
                _row(Icons.play_circle_outline_rounded, 'How LinkUp works',
                    onTap: () => push(context, IntroScreen(onDone: () => Navigator.pop(context)))),
                _row(Icons.chat_outlined, 'Send feedback', onTap: _feedback),
                _row(Icons.privacy_tip_outlined, 'Privacy policy', onTap: () => _page('/privacy')),
                _row(Icons.description_outlined, 'Terms of use', onTap: () => _page('/terms')),
                if (_me['is_admin'] == true) _row(Icons.admin_panel_settings_outlined, 'Admin page', onTap: () => _page('/admin')),
                _row(Icons.logout_rounded, 'Log out', onTap: Session.logout),
              ]),
            ),
          ]);
        },
      ),
    );
  }

  Widget _row(IconData icon, String label, {String? trailing, required VoidCallback onTap}) => ListTile(
        leading: Icon(icon, color: C.blue),
        title: Text(tr(label), style: const TextStyle(fontWeight: FontWeight.w600)),
        trailing: trailing == null ? const Icon(Icons.chevron_right_rounded) : Text(trailing, style: TextStyle(color: C.muted)),
        onTap: onTap,
      );

  Widget _plusCard(Map<String, dynamic> plus) {
    final until = parseTime(plus['until']);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: C.blue,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('LinkUp+', style: TextStyle(color: Colors.white, fontFamily: 'Display', fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text('App colours, expense reports for Excel, and squads of up to 200 people.', style: TextStyle(color: Colors.white, height: 1.4)),
        const SizedBox(height: 12),
        if (plus['active'] == true)
          Text('Active until ${until == null ? '' : shortDate(until)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))
        else ...[
          PillButton('${rupees(plus['price_paise'] as int)} for ${plus['days']} days', dark: true, onTap: _buy),
          const SizedBox(height: 8),
          const Text('One payment. It does not renew by itself.', style: TextStyle(color: Colors.white, fontSize: 12.5)),
        ],
      ]),
    );
  }
}

/// Row of colour circles (app colour, squad colour).
class ColorDots extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onPick;
  const ColorDots({super.key, required this.selected, required this.onPick});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 12, runSpacing: 12, children: [
        for (final name in C.accents.keys)
          Semantics(
            button: true,
            selected: selected == name,
            label: name,
            child: Pressable(
              onTap: () => onPick(name),
              child: AnimatedContainer(
                duration: Motion.s.d(200),
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: C.accentOf(name),
                  shape: BoxShape.circle,
                  border: Border.all(color: selected == name ? C.ink : Colors.transparent, width: 3),
                ),
                child: selected == name ? const Icon(Icons.check_rounded, color: Colors.white) : null,
              ),
            ),
          ),
      ]);
}

/// People you blocked, with an Unblock button.
class BlockedScreen extends StatefulWidget {
  const BlockedScreen({super.key});
  @override
  State<BlockedScreen> createState() => _BlockedScreenState();
}

class _BlockedScreenState extends State<BlockedScreen> {
  List<Map<String, dynamic>>? _users;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Api.get('/blocks') as List;
      if (mounted) setState(() => _users = r.map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _unblock(Map<String, dynamic> u) async {
    try {
      await Api.delete('/users/${u['id']}/block');
      await Session.refreshMe();
      await _load();
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final users = _users;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Blocked people'), style: const TextStyle(fontWeight: FontWeight.w800))),
      body: users == null
          ? const Center(child: CircularProgressIndicator())
          : users.isEmpty
              ? Center(child: Text(tr('Nobody here yet'), style: TextStyle(color: C.muted)))
              : ListView(children: [
                  for (final u in users)
                    ListTile(
                      leading: Avatar(u, size: 42),
                      title: Text('${u['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('@${u['username']}'),
                      trailing: TextButton(onPressed: () => _unblock(u), child: Text(tr('Unblock'))),
                    ),
                ]),
    );
  }
}
