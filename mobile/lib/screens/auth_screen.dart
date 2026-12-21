import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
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
          : await Api.post('/auth/login', {'login': _login.text.trim(), 'password': _password.text});
      await Session.loggedIn(Map<String, dynamic>.from(res as Map));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = Motion.s.d(350);
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: C.topWash),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const LinkUpLogo(size: 72),
                  const SizedBox(height: 22),
                  AnimatedSwitcher(
                    duration: d,
                    child: Text(_signup ? 'Make your account' : 'Welcome back 👋',
                        key: ValueKey(_signup), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -1)),
                  ),
                  const SizedBox(height: 6),
                  const Text('plan it. split it. dump it.', style: TextStyle(color: C.sub, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 26),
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
                      labelText: _signup ? 'Password (8+ characters)' : 'Password',
                      suffixIcon: IconButton(
                        tooltip: _hide ? 'Show password' : 'Hide password',
                        icon: Icon(_hide ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                        onPressed: () => setState(() => _hide = !_hide),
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
                            title: const Text("I'm 18 or older and agree to the Terms & Privacy Policy", style: TextStyle(fontSize: 13)),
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
                            decoration: BoxDecoration(color: const Color(0xFFFFE8EC), borderRadius: BorderRadius.circular(16)),
                            child: Text(_error!, style: const TextStyle(color: Color(0xFFB0305A), fontWeight: FontWeight.w600)),
                          ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: PillButton(_signup ? 'Create account' : 'Log in', busy: _busy,
                        onTap: (_signup && !_adult) ? null : _submit),
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: TextButton(
                      onPressed: () => setState(() {
                        _signup = !_signup;
                        _error = null;
                      }),
                      child: Text(_signup ? 'I already have an account' : "New here? Create an account",
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  // Which LinkUp server to use: your PC on Wi-Fi now, the AWS address later.
                  Center(
                    child: TextButton.icon(
                      icon: const Icon(Icons.dns_rounded, size: 16, color: C.muted),
                      label: Text('Server: ${Api.base}', style: const TextStyle(color: C.muted, fontSize: 12)),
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
        ),
      ),
    );
  }

  List<Widget> _loginFields() => [
        TextField(
          controller: _login,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.username],
          decoration: const InputDecoration(labelText: 'Email or username'),
        ),
        const SizedBox(height: 12),
      ];

  List<Widget> _signupFields() => [
        for (final (i, w) in [
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Your name')),
          TextField(
            controller: _username,
            decoration: const InputDecoration(labelText: 'Username', prefixText: '@', helperText: 'letters, numbers, . and _'),
          ),
          TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
        ].indexed)
          FadeSlideIn(
            delay: Motion.s.stagger(i, 60),
            from: const Offset(0, 14),
            child: Padding(padding: const EdgeInsets.only(bottom: 12), child: w),
          ),
      ];
}
