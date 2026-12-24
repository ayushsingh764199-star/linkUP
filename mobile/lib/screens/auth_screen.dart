import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/session.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/extras.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';

/// Log in / Sign up. The form morphs between the two (fields slide in and out).
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _signup = false;
  bool _busy = false;
  bool _adult = false;
  bool _hide = true;
  String? _error;
  final _login = TextEditingController();
  final _email = TextEditingController();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  bool _needsCode = false; // two-step login: the password was right, now the 6 digits

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = _signup
          ? await Api.post('/auth/signup', {
              'email': _email.text.trim(),
              'name': _name.text.trim(),
              'username': _username.text.trim().toLowerCase(),
              'password': _password.text,
              'is_adult': _adult,
            })
          : await Api.post('/auth/login', {
              'login': _login.text.trim(),
              'password': _password.text,
              if (_needsCode) 'code': _code.text.trim(),
            });
      if ((res as Map)['needs_code'] == true) {
        if (mounted) setState(() => _needsCode = true);
        return;
      }
      await Session.loggedIn(Map<String, dynamic>.from(res));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _demo() async {
    setState(() => _busy = true);
    try {
      await Session.startDemo();
    } catch (_) {
      if (mounted) toast(context, "The demo couldn't start. Close the app and try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = Motion.s.d(350);
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          LinkField(
            color: C.blue,
            line: Colors.white.withOpacity(.13),
            child: SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 468),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 30),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Row(children: [
                        LinkUpLogo(size: 40, tile: false, light: true),
                        SizedBox(width: 10),
                        Text('linkup', style: TextStyle(fontFamily: 'Display', color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.6)),
                      ]),
                      const SizedBox(height: 44),
                      for (final (i, line) in const ['Plan it.', 'Split it.', 'Dump it.'].indexed)
                        FadeSlideIn(
                          delay: Motion.s.stagger(i, 110),
                          from: const Offset(-24, 0),
                          child: Text(line,
                              style: TextStyle(fontFamily: 'Display', color: i == 2 ? C.lime : Colors.white, fontSize: 52, height: .98, fontWeight: FontWeight.w800, letterSpacing: -2)),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AnimatedSwitcher(
                    duration: d,
                    child: Text(tr(_signup ? 'Make your account' : 'Log in'),
                        key: ValueKey(_signup), style: const TextStyle(fontFamily: 'Display', fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -.6)),
                  ),
                  const SizedBox(height: 16),
                  AnimatedSize(
                    duration: d,
                    curve: Curves.easeOutCubic,
                    child: Column(children: _signup ? _signupFields() : _loginFields()),
                  ),
                  TextField(
                    controller: _password,
                    obscureText: _hide,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: tr(_signup ? 'Password (8+ characters)' : 'Password'),
                      suffixIcon: IconButton(
                        tooltip: _hide ? 'Show password' : 'Hide password',
                        icon: Icon(_hide ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                        onPressed: () => setState(() => _hide = !_hide),
                      ),
                    ),
                  ),
                  if (_needsCode && !_signup)
                    FadeSlideIn(
                      from: const Offset(0, 14),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: TextField(
                          controller: _code,
                          autofocus: true,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: tr('6-digit code'),
                            helperMaxLines: 2,
                            helperText: tr('Open your authenticator app, or use a recovery code'),
                          ),
                        ),
                      ),
                    ),
                  AnimatedSize(
                    duration: d,
                    child: _signup
                        ? CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: _adult,
                            onChanged: (v) => setState(() => _adult = v ?? false),
                            title: Text(tr("I'm 18 or older and agree to the Terms & Privacy Policy"), style: TextStyle(fontSize: 13)),
                          )
                        : const SizedBox(height: 12),
                  ),
                  AnimatedSwitcher(
                    duration: d,
                    child: _error == null
                        ? const SizedBox.shrink()
                        : Container(
                            key: ValueKey(_error),
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(color: C.errBg, borderRadius: BorderRadius.circular(16)),
                            child: Text(_error!, style: TextStyle(color: C.err, fontWeight: FontWeight.w600)),
                          ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: PillButton(_signup ? 'Create account' : 'Log in', busy: _busy,
                        onTap: (_signup && !_adult) ? null : _submit),
                  ),
                  if (!kIsWeb) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 52),
                          foregroundColor: C.ink,
                          side: BorderSide(color: C.ink, width: 1.5),
                          shape: const StadiumBorder(),
                        ),
                        onPressed: _busy ? null : _demo,
                        child: Text(tr('Try the demo'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Text(tr('No account needed. Sample friends, only on this phone.'),
                          textAlign: TextAlign.center, style: TextStyle(color: C.muted, fontSize: 13)),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Center(
                    child: TextButton(
                      onPressed: () => setState(() {
                        _signup = !_signup;
                        _needsCode = false;
                        _error = null;
                      }),
                      child: Text(tr(_signup ? 'I already have an account' : 'New here? Create an account'),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    for (final (label, path) in const [('Terms of use', '/terms'), ('Privacy policy', '/privacy')])
                      TextButton(
                        onPressed: () => launchUrl(Uri.parse('${Api.base}$path'), mode: LaunchMode.externalApplication),
                        child: Text(tr(label), style: TextStyle(color: C.muted, fontSize: 12)),
                      ),
                  ]),
                  // Which LinkUp server to use: your PC on Wi-Fi now, the AWS address later.
                  Center(
                    child: TextButton.icon(
                      icon: Icon(Icons.dns_rounded, size: 16, color: C.muted),
                      label: Text('Server: ${Api.base}', style: TextStyle(color: C.muted, fontSize: 12)),
                      onPressed: () async {
                        final v = await askText(context, 'Server address',
                            hint: 'http://192.168.1.7:8000', initial: Api.base, ok: 'Use this');
                        if (v == null) return;
                        await Session.setServer(v);
                        setState(() {});
                      },
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  List<Widget> _loginFields() => [
        TextField(
          controller: _login,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.username],
          decoration: InputDecoration(labelText: tr('Email or username')),
        ),
        const SizedBox(height: 12),
      ];

  List<Widget> _signupFields() => [
        for (final (i, w) in [
          TextField(controller: _name, decoration: InputDecoration(labelText: tr('Your name'))),
          TextField(
            controller: _username,
            decoration: InputDecoration(labelText: tr('Username'), prefixText: '@', helperText: tr('letters, numbers, . and _')),
          ),
          TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: tr('Email'))),
        ].indexed)
          FadeSlideIn(
            delay: Motion.s.stagger(i, 60),
            from: const Offset(0, 14),
            child: Padding(padding: const EdgeInsets.only(bottom: 12), child: w),
          ),
      ];
}
