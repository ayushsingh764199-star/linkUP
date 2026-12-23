import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import 'users_list_screen.dart';

/// Find friends by name or @username. Shows people from your squads first.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _results = [];
  List<Map<String, dynamic>> _suggested = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    Api.get('/users/suggested').then((r) {
      if (mounted) setState(() => _suggested = (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  /// Wait until typing pauses for 300 ms before searching (saves server requests).
  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      if (v.trim().isEmpty) {
        setState(() => _results = []);
        return;
      }
      setState(() => _loading = true);
      try {
        final r = await Api.get('/users/search', {'q': v});
        if (mounted) setState(() => _results = (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
      } catch (e) {
        if (mounted) toast(context, e);
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final showing = _q.text.trim().isEmpty ? _suggested : _results;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: C.topWash),
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(children: [
                RoundButton(Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.pop(context)),
                const SizedBox(width: 10),
                Expanded(
                  child: Hero(
                    tag: 'search',
                    child: Material(
                      color: Colors.transparent,
                      child: TextField(
                        controller: _q,
                        autofocus: true,
                        onChanged: _changed,
                        decoration: InputDecoration(
                          hintText: tr('Search people'),
                          prefixIcon: const Icon(Icons.search_rounded),
                          fillColor: C.card,
                          suffixIcon: _loading
                              ? const Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 2))
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
            if (_q.text.trim().isEmpty && _suggested.isNotEmpty) const Heading('People in your squads'),
            Expanded(
              child: showing.isEmpty
                  ? Center(
                      child: Text(_q.text.trim().isEmpty ? 'Search for friends by name or @username' : 'No one found',
                          style: TextStyle(color: C.muted)))
                  : ListView.builder(
                      itemCount: showing.length,
                      itemBuilder: (_, i) => FadeSlideIn(
                        key: ValueKey(showing[i]['id']),
                        delay: Motion.s.stagger(i, 30),
                        from: const Offset(0, 16),
                        child: UserRow(showing[i]),
                      ),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
