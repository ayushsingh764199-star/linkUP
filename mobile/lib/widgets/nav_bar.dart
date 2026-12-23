import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/extras.dart';
import '../motion/motion.dart';

/// The floating dark navigation from the design:
///   (chat)   [ (home) Home ](+)   (profile)
/// The selected tab stretches into a pill with its label; the + spins into × while its menu is open.
class FloatingNav extends StatelessWidget {
  final int index; // 0 squads, 1 home, 2 profile
  final ValueChanged<int> onTab;
  final VoidCallback onPlus;
  final bool plusOpen;
  final int squadsBadge;
  const FloatingNav({super.key, required this.index, required this.onTab, required this.onPlus, this.plusOpen = false, this.squadsBadge = 0});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _Tab(icon: Icons.chat_bubble_outline_rounded, label: 'Squads', selected: index == 0, onTap: () => onTab(0), badge: squadsBadge),
        Row(mainAxisSize: MainAxisSize.min, children: [
          _Tab(icon: Icons.home_rounded, label: 'Home', selected: index == 1, onTap: () => onTab(1)),
          Transform.translate(
            offset: const Offset(-12, 0),
            child: Semantics(
              button: true,
              label: 'Create',
              child: Pressable(
                onTap: onPlus,
                child: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: C.blue,
                    shape: BoxShape.circle,
                    border: Border.all(color: C.card, width: 4),
                    boxShadow: [BoxShadow(color: C.blue.withOpacity(.4), blurRadius: 24, offset: const Offset(0, 10))],
                  ),
                  child: AnimatedRotation(
                    turns: plusOpen ? .125 : 0,
                    duration: Motion.s.d(380),
                    curve: Motion.s.springy ? Curves.easeOutBack : Curves.easeOut,
                    child: const Icon(Icons.add_rounded, color: Colors.white, size: 30),
                  ),
                ),
              ),
            ),
          ),
        ]),
        _Tab(icon: Icons.person_outline_rounded, label: 'Me', selected: index == 2, onTap: () => onTab(2)),
      ],
    );
  }
}

class _Tab extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badge;
  const _Tab({required this.icon, required this.label, required this.selected, required this.onTap, this.badge = 0});

  @override
  Widget build(BuildContext context) {
    final d = Motion.s.d(420);
    final curve = Motion.s.springy ? Curves.easeOutBack : Curves.easeOut;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Pressable(
        onTap: onTap,
        child: Stack(clipBehavior: Clip.none, children: [
          AnimatedContainer(
            duration: d,
            curve: curve,
            height: 56,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), boxShadow: Motion.s.blur ? null : C.deep()),
            child: Glass(
              color: C.night,
              child: Padding(
                padding: EdgeInsets.only(left: 8, right: selected ? 22 : 8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
              AnimatedContainer(
                duration: d,
                curve: curve,
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: selected ? Colors.white : Colors.transparent, shape: BoxShape.circle),
                child: Icon(icon, size: 21, color: selected ? const Color(0xFF0E1726) : Colors.white),
              ),
              AnimatedSize(
                duration: d,
                curve: curve,
                child: selected
                    ? Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Text(tr(label), style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
                      )
                    : const SizedBox.shrink(),
              ),
            ]),
              ),
            ),
          ),
          if (badge > 0) Positioned(right: -2, top: -2, child: _Dot(badge)),
        ]),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  final int n;
  const _Dot(this.n);
  @override
  Widget build(BuildContext context) => PopIn(
        key: ValueKey(n),
        child: Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(color: C.spark, shape: BoxShape.circle, border: Border.all(color: C.card, width: 2)),
        ),
      );
}
