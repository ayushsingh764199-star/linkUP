import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';

/// Add an expense: amount, who paid, and how to split (equal / exact / % / shares).
class AddExpenseSheet extends StatefulWidget {
  final int squadId;
  final int? planId;
  final List<Map<String, dynamic>> members;
  const AddExpenseSheet({super.key, required this.squadId, this.planId, required this.members});
  @override
  State<AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<AddExpenseSheet> {
  final _desc = TextEditingController();
  final _amount = TextEditingController();
  late int _paidBy = Session.myId;
  String _mode = 'equal';
  late final Set<int> _people = widget.members.map((m) => m['id'] as int).toSet();
  final Map<int, TextEditingController> _values = {};
  bool _busy = false;

  TextEditingController _v(int id) => _values.putIfAbsent(id, () => TextEditingController());

  int? get _total => parsePaise(_amount.text);

  String _hint(int id) {
    final total = _total ?? 0;
    if (_people.isEmpty) return '';
    return switch (_mode) {
      'equal' => rupees(total ~/ _people.length),
      'exact' => '₹',
      'percent' => '%',
      _ => 'shares',
    };
  }

  Future<void> _save() async {
    final total = _total;
    if (_desc.text.trim().isEmpty || total == null || total <= 0) {
      toast(context, 'Add what it was for and the amount');
      return;
    }
    if (_people.isEmpty) {
      toast(context, 'Pick who shares it');
      return;
    }
    final values = <String, num>{};
    if (_mode != 'equal') {
      for (final id in _people) {
        final text = _v(id).text.trim();
        final n = _mode == 'exact' ? parsePaise(text) : num.tryParse(text);
        if (n == null) {
          toast(context, 'Fill in a value for everyone ticked');
          return;
        }
        values['$id'] = n;
      }
    }
    setState(() => _busy = true);
    try {
      await Api.post('/squads/${widget.squadId}/expenses', {
        'description': _desc.text.trim(),
        'amount_paise': total,
        'paid_by': _paidBy,
        'split': _mode,
        'participants': _people.toList(),
        'values': values,
        if (widget.planId != null) 'plan_id': widget.planId,
      });
      if (mounted) Navigator.pop(context, true);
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
        height: MediaQuery.sizeOf(context).height * .85,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 30), children: [
          Text(tr('Add expense'), style: TextStyle(fontFamily: 'Display', fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          TextField(controller: _desc, maxLength: 100, decoration: InputDecoration(labelText: tr('What was it?'), hintText: tr('Dinner at the shack'), counterText: '')),
          const SizedBox(height: 10),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontFamily: 'Display', fontSize: 28, fontWeight: FontWeight.w800),
            decoration: const InputDecoration(prefixText: '₹ ', hintText: '0'),
          ),
          const Heading('Paid by', padding: EdgeInsets.fromLTRB(2, 18, 2, 8)),
          SizedBox(
            height: 46,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final m in widget.members)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    avatar: Avatar(m, size: 24),
                    label: Text(m['id'] == Session.myId ? 'You' : '${m['name']}'),
                    selected: _paidBy == m['id'],
                    onSelected: (_) => setState(() => _paidBy = m['id'] as int),
                  ),
                ),
            ]),
          ),
          const Heading('Split', padding: EdgeInsets.fromLTRB(2, 18, 2, 8)),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'equal', label: Text(tr('Equal'))),
              ButtonSegment(value: 'exact', label: Text('₹')),
              ButtonSegment(value: 'percent', label: Text('%')),
              ButtonSegment(value: 'shares', label: Text(tr('Shares'))),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 8),
          for (final (i, m) in widget.members.indexed)
            FadeSlideIn(
              key: ValueKey('${m['id']}$_mode'),
              delay: Motion.s.stagger(i, 30),
              from: const Offset(0, 10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Checkbox(
                    value: _people.contains(m['id']),
                    onChanged: (v) => setState(() => v == true ? _people.add(m['id'] as int) : _people.remove(m['id'])),
                  ),
                  Avatar(m, size: 32),
                  const SizedBox(width: 10),
                  Expanded(child: Text(m['id'] == Session.myId ? 'You' : '${m['name']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                  if (_people.contains(m['id']))
                    _mode == 'equal'
                        ? Text(_hint(m['id'] as int), style: TextStyle(color: C.muted, fontWeight: FontWeight.w700))
                        : SizedBox(
                            width: 96,
                            child: TextField(
                              controller: _v(m['id'] as int),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              textAlign: TextAlign.end,
                              decoration: InputDecoration(hintText: _hint(m['id'] as int), isDense: true),
                            ),
                          ),
                ]),
              ),
            ),
          const SizedBox(height: 20),
          PillButton('Save expense', icon: Icons.check_rounded, busy: _busy, onTap: _save),
        ]),
      ),
    );
  }
}
