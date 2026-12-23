import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api.dart';
import '../core/device.dart';
import '../core/session.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';

/// Edit profile + settings: UPI ID, motion quality, download my data, log out, delete account.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});
  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final me = Map<String, dynamic>.from(Session.me.value ?? {});
  late final _name = TextEditingController(text: me['name'] as String? ?? '');
  late final _username = TextEditingController(text: me['username'] as String? ?? '');
  late final _bio = TextEditingController(text: me['bio'] as String? ?? '');
  late final _upi = TextEditingController(text: me['upi_id'] as String? ?? '');
  bool _saving = false;
  bool _reduce = Motion.userReduced;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await Api.patch('/users/me', {
        'name': _name.text.trim(),
        'username': _username.text.trim(),
        'bio': _bio.text.trim(),
        'upi_id': _upi.text.trim(),
      });
      await Session.refreshMe();
      if (mounted) {
        toast(context, 'Saved ✓');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _avatar() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (f == null) return;
    try {
      await Api.upload('/users/me/avatar', [f], field: 'file');
      await Session.refreshMe();
      setState(() {});
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _export() async {
    try {
      final data = await Api.get('/users/me/export');
      final text = const JsonEncoder.withIndent('  ').convert(data);
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) toast(context, 'Your data (${text.length ~/ 1024 + 1} KB) is copied — paste it anywhere to save it.');
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> _delete() async {
    final ok = await confirm(context, 'Delete your account?',
        'Your profile, posts and comments are removed for good. Friends keep correct money balances.',
        yes: 'Continue', danger: true);
    if (!ok || !mounted) return;
    final pw = await askText(context, 'Type your password to confirm', obscure: true, ok: 'Delete forever');
    if (pw == null || pw.isEmpty) return;
    try {
      await Api.post('/users/me/delete', {'password': pw});
      await Session.logout();
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.tint,
      appBar: AppBar(
        backgroundColor: C.tint,
        title: Text(tr('Edit profile'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          TextButton(onPressed: _saving ? null : _save, child: Text(tr('Save'), style: TextStyle(fontWeight: FontWeight.w800))),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
        Center(
          child: Pressable(
            onTap: _avatar,
            child: Stack(children: [
              ValueListenableBuilder(
                valueListenable: Session.me,
                builder: (_, m, __) => Avatar(m, size: 96, radius: .36),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: CircleAvatar(radius: 16, backgroundColor: C.blue, child: Icon(Icons.camera_alt_rounded, size: 16, color: Colors.white)),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Column(children: [
            TextField(controller: _name, maxLength: 50, decoration: InputDecoration(labelText: tr('Name'), counterText: '')),
            const SizedBox(height: 10),
            TextField(controller: _username, maxLength: 30, decoration: InputDecoration(labelText: tr('Username'), prefixText: '@', counterText: '')),
            const SizedBox(height: 10),
            TextField(controller: _bio, maxLength: 160, maxLines: 3, minLines: 1, decoration: InputDecoration(labelText: tr('Bio'))),
            const SizedBox(height: 4),
            TextField(
              controller: _upi,
              decoration: InputDecoration(labelText: tr('UPI ID (for getting paid back)'), hintText: tr('yourname@okaxis')),
            ),
          ]),
        ),
        const Heading('Smoothness', padding: EdgeInsets.fromLTRB(8, 24, 8, 8)),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ValueListenableBuilder(
              valueListenable: Motion.spec,
              builder: (_, s, __) => Row(children: [
                Icon(Icons.speed_rounded, color: C.blue),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${tr('This phone')}: ${s.label}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(Device.about, style: TextStyle(color: C.muted, fontSize: 12.5)),
                    if (Device.note != null) Text(tr(Device.note!), style: TextStyle(color: C.muted, fontSize: 12.5)),
                  ]),
                ),
              ]),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _reduce,
              title: Text(tr('Reduce effects')),
              subtitle: Text(tr('Turns off blur, confetti and parallax. Use on older phones.')),
              onChanged: (v) async {
                await Motion.setUserReduced(v);
                setState(() => _reduce = v);
              },
            ),
          ]),
        ),
        const Heading('Account', padding: EdgeInsets.fromLTRB(8, 24, 8, 8)),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            ListTile(leading: const Icon(Icons.download_rounded), title: Text(tr('Download my data')), onTap: _export),
            ListTile(
              leading: const Icon(Icons.logout_rounded),
              title: Text(tr('Log out')),
              onTap: () => Session.logout(),
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever_rounded, color: C.heart),
              title: Text(tr('Delete account'), style: TextStyle(color: C.heart, fontWeight: FontWeight.w700)),
              onTap: _delete,
            ),
          ]),
        ),
      ]),
    );
  }
}
