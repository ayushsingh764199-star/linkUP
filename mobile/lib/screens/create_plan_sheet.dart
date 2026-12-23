import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';
import 'plan_screen.dart';

/// "New plan" sheet. If [squadId] is null, first asks which squad.
Future<void> showCreatePlanSheet(BuildContext context, {int? squadId, String? location}) async {
  var sid = squadId;
  if (sid == null) {
    final squads = (await Api.get('/squads') as List).cast<Map>();
    if (!context.mounted) return;
    if (squads.isEmpty) {
      toast(context, 'Make or join a squad first');
      return;
    }
    sid = squads.length == 1
        ? squads.first['id'] as int
        : await showModalBottomSheet<int>(
            context: context,
            builder: (ctx) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(tr('Plan with which squad?'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                for (final s in squads)
                  ListTile(
                    leading: Text('${s['emoji']}', style: const TextStyle(fontSize: 24)),
                    title: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    onTap: () => Navigator.pop(ctx, s['id'] as int),
                  ),
              ]),
            ),
          );
    if (sid == null || !context.mounted) return;
  }
  final planId = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CreatePlan(squadId: sid!, location: location),
  );
  if (planId != null && context.mounted) await push(context, PlanScreen(planId: planId));
}

/// Quick-start templates.
const _templates = [
  ('🍿', 'Movie night', ['Fri night', 'Sat night'], ['Snacks', 'Pick the movie']),
  ('🎂', 'Birthday', ['This weekend', 'Next weekend'], ['Cake', 'Decorations', 'Gift']),
  ('✈️', 'Trip', ['Next month', 'Long weekend'], ['Book tickets', 'Book stay', 'Speaker']),
  ('🎉', 'Party', ['Sat 8pm', 'Sun 6pm'], ['Drinks', 'Music', 'Ice']),
];

class _CreatePlan extends StatefulWidget {
  final int squadId;
  final String? location;
  const _CreatePlan({required this.squadId, this.location});
  @override
  State<_CreatePlan> createState() => _CreatePlanState();
}

class _CreatePlanState extends State<_CreatePlan> {
  final _title = TextEditingController();
  late final _location = TextEditingController(text: widget.location ?? '');
  final _question = TextEditingController(text: 'When works?');
  final List<TextEditingController> _options = [TextEditingController(), TextEditingController()];
  final List<TextEditingController> _items = [];
  DateTime? _startsAt;
  int _closeHours = 24; // 0 = never
  bool _weekly = false;
  bool _busy = false;

  void _useTemplate((String, String, List<String>, List<String>) t) {
    setState(() {
      _title.text = '${t.$2} ${t.$1}';
      for (final c in _options) {
        c.dispose();
      }
      _options
        ..clear()
        ..addAll(t.$3.map((o) => TextEditingController(text: o)));
      _items
        ..clear()
        ..addAll(t.$4.map((o) => TextEditingController(text: o)));
    });
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 730)), initialDate: _startsAt ?? now);
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 19, minute: 0));
    if (t == null) return;
    setState(() => _startsAt = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Future<void> _create() async {
    if (_title.text.trim().isEmpty) {
      toast(context, 'Give the plan a name');
      return;
    }
    setState(() => _busy = true);
    try {
      final options = _options.map((c) => c.text.trim()).where((s) => s.isNotEmpty).toList();
      final p = await Api.post('/squads/${widget.squadId}/plans', {
        'title': _title.text.trim(),
        'location': _location.text.trim(),
        if (_startsAt != null) 'starts_at': _startsAt!.toUtc().toIso8601String(),
        if (_weekly && _startsAt != null) 'repeat_weekly': true,
        'poll_question': options.isEmpty ? '' : _question.text.trim(),
        'options': options,
        if (options.isNotEmpty && _closeHours > 0)
          'poll_closes_at': DateTime.now().add(Duration(hours: _closeHours)).toUtc().toIso8601String(),
        'checklist': _items.map((c) => c.text.trim()).where((s) => s.isNotEmpty).toList(),
      });
      if (mounted) Navigator.pop(context, (p as Map)['id'] as int);
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .88,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 30), children: [
          Text(tr('New plan'), style: TextStyle(fontFamily: 'Display', fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final (i, t) in _templates.indexed)
                PopIn(
                  delay: Motion.s.stagger(i, 50),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Pressable(onTap: () => _useTemplate(t), child: Chip2('${t.$1} ${t.$2}')),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 14),
          TextField(controller: _title, maxLength: 80, decoration: InputDecoration(labelText: tr("What's the plan?"), counterText: '')),
          const SizedBox(height: 10),
          TextField(controller: _location, decoration: InputDecoration(labelText: tr('Where? (optional)'), prefixIcon: Icon(Icons.place_outlined))),
          const SizedBox(height: 10),
          Pressable(
            onTap: _pickTime,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: C.field, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                Icon(Icons.schedule_rounded, color: C.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(_startsAt == null ? 'When? (optional — or let the poll decide)' : whenLabel(_startsAt!),
                      style: TextStyle(color: _startsAt == null ? C.muted : C.ink, fontWeight: FontWeight.w600)),
                ),
                if (_startsAt != null)
                  IconButton(tooltip: 'Clear time', icon: const Icon(Icons.close_rounded), onPressed: () => setState(() {
                    _startsAt = null;
                    _weekly = false;
                  })),
              ]),
            ),
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 6),
            secondary: const Icon(Icons.repeat_rounded),
            title: Text(tr('Repeat every week')),
            value: _weekly,
            onChanged: (v) => _startsAt == null && v ? toast(context, 'Pick a date and time first') : setState(() => _weekly = v),
          ),
          const Heading('Poll', padding: EdgeInsets.fromLTRB(2, 20, 2, 8)),
          TextField(controller: _question, decoration: InputDecoration(labelText: tr('Question'))),
          const SizedBox(height: 8),
          for (final (i, c) in _options.indexed)
            FadeSlideIn(
              key: ObjectKey(c),
              from: const Offset(0, 12),
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  controller: c,
                  decoration: InputDecoration(
                    hintText: 'Option ${i + 1}',
                    suffixIcon: _options.length > 1
                        ? IconButton(tooltip: 'Remove option', icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _options.removeAt(i)))
                        : null,
                  ),
                ),
              ),
            ),
          if (_options.length < 10)
            TextButton.icon(
              onPressed: () => setState(() => _options.add(TextEditingController())),
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('Add option')),
            ),
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(tr('Voting closes:'), style: TextStyle(color: C.muted)),
            for (final (h, label) in const [(1, '1h'), (3, '3h'), (24, '1 day'), (72, '3 days'), (0, 'never')])
              ChoiceChip(
                label: Text(label),
                selected: _closeHours == h,
                onSelected: (_) => setState(() => _closeHours = h),
              ),
          ]),
          const Heading("Who's bringing what", padding: EdgeInsets.fromLTRB(2, 20, 2, 8)),
          for (final (i, c) in _items.indexed)
            Padding(
              key: ObjectKey(c),
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                controller: c,
                decoration: InputDecoration(
                  hintText: tr('Item'),
                  suffixIcon: IconButton(tooltip: 'Remove item', icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _items.removeAt(i))),
                ),
              ),
            ),
          TextButton.icon(
            onPressed: () => setState(() => _items.add(TextEditingController())),
            icon: const Icon(Icons.add_rounded),
            label: Text(tr('Add item')),
          ),
          const SizedBox(height: 16),
          PillButton('Create plan', busy: _busy, onTap: _create, icon: Icons.check_rounded),
        ]),
      ),
    );
  }
}
