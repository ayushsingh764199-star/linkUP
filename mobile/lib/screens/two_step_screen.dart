import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/api.dart';
import '../core/lang.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/common.dart';

/// Turn two-step login on or off: password → scan QR → type a code → save recovery codes.
class TwoStepScreen extends StatefulWidget {
  const TwoStepScreen({super.key});
  @override
  State<TwoStepScreen> createState() => _TwoStepScreenState();
}

class _TwoStepScreenState extends State<TwoStepScreen> {
  Map<String, dynamic>? _setup; // secret + uri while setting up
  List<String>? _recovery; // shown once, right after switching on
  final _code = TextEditingController();
  bool _busy = false;

  bool get _on => Session.me.value?['two_step'] == true;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    final pw = await askText(context, 'Type your password', obscure: true, ok: 'Continue');
    if (pw == null || pw.isEmpty) return;
    await _run(() async => _setup = Map<String, dynamic>.from(await Api.post('/auth/2fa/setup', {'password': pw}) as Map));
  }

  Future<void> _enable() => _run(() async {
        final r = await Api.post('/auth/2fa/enable', {'code': _code.text.trim()}) as Map;
        _recovery = (r['recovery_codes'] as List).cast<String>();
        _setup = null;
        await Session.refreshMe();
      });

  Future<void> _disable() async {
    final pw = await askText(context, 'Type your password', obscure: true, ok: 'Turn off');
    if (pw == null || pw.isEmpty) return;
    await _run(() async {
      await Api.post('/auth/2fa/disable', {'password': pw});
      _recovery = null;
      await Session.refreshMe();
    });
  }

  @override
  Widget build(BuildContext context) {
    final setup = _setup, recovery = _recovery;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Two-step login'), style: const TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (recovery != null) ...[
          const Text('Two-step login is on ✓', style: TextStyle(fontFamily: 'Display', fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          const Text('Save these recovery codes somewhere safe. If you lose your phone, each one lets you log in once. '
              "You won't see them again.", style: TextStyle(height: 1.5)),
          const SizedBox(height: 16),
          AppCard(child: SelectableText(recovery.join('\n'), style: const TextStyle(fontSize: 18, height: 1.7, letterSpacing: 1.5))),
          const SizedBox(height: 16),
          PillButton('Copy', icon: Icons.copy_rounded, onTap: () {
            Clipboard.setData(ClipboardData(text: recovery.join('\n')));
            toast(context, 'Copied');
          }),
          const SizedBox(height: 10),
          PillButton('Done', dark: true, onTap: () => Navigator.pop(context)),
        ] else if (setup != null) ...[
          const Text('1. Add LinkUp to your authenticator app', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text('Scan this with Google Authenticator, or type the key in by hand.', style: TextStyle(color: C.sub, height: 1.5)),
          const SizedBox(height: 14),
          Center(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
              child: QrImageView(data: '${setup['uri']}', size: 200),
            ),
          ),
          const SizedBox(height: 10),
          SelectableText('${setup['secret']}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1)),
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: '${setup['secret']}'));
              toast(context, 'Copied');
            },
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: Text(tr('Copy')),
          ),
          const SizedBox(height: 14),
          const Text('2. Type the 6 digits it shows', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            onSubmitted: (_) => _enable(),
            decoration: InputDecoration(labelText: tr('6-digit code'), counterText: ''),
          ),
          const SizedBox(height: 14),
          PillButton('Turn on', busy: _busy, onTap: _enable),
        ] else ...[
          const Icon(Icons.verified_user_rounded, size: 60, color: C.sky),
          const SizedBox(height: 16),
          const Text('With two-step login, a stolen password is not enough. Logging in also needs a 6-digit code from an '
              'authenticator app on your phone.', textAlign: TextAlign.center, style: TextStyle(height: 1.5)),
          const SizedBox(height: 24),
          _on
              ? PillButton('Turn off', dark: true, busy: _busy, onTap: _disable)
              : PillButton('Turn on', busy: _busy, onTap: _start),
        ],
      ]),
    );
  }
}
