import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/extras.dart';
import '../motion/motion.dart';

/// The bottom bar: one solid piece with the create button in the middle.
/// A small lime dash slides under the tab you're on.
class FloatingNav extends StatelessWidget {
  final int index; // 0 squads, 1 home, 2 profile
  final ValueChanged<int> onTab;
  final VoidCallback onPlus;
  final VoidCallback? onExplore; // null = feature is switched off
  final bool plusOpen;
  final int squadsBadge;
  const FloatingNav({super.key, required this.index, required this.onTab, required this.onPlus, this.onExplore, this.plusOpen = false, this.squadsBadge = 0});

  @override
  Widget build(BuildContext context) {
    final slots = onExplore == null ? 4 : 5;
    final at = switch (index) { 1 => 0, 0 => 1, _ => slots - 1 };
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: C.deep()),
          child: Glass(
            radius: 20,
            color: C.night,
            child: SizedBox(
              height: 66,
              child: Stack(children: [
                AnimatedAlign(
                  duration: Motion.s.d(320),
                  curve: Motion.s.springy ? Curves.easeOutBack : Curves.easeOut,
                  alignment: Alignment(-1 + 2 * at / (slots - 1), 1),
                  child: FractionallySizedBox(
                    widthFactor: 1 / slots,
                    child: Center(
                      heightFactor: 1,
                      child: Container(
                        width: 20,
                        height: 3,
                        margin: const EdgeInsets.only(bottom: 7),
                        decoration: BoxDecoration(color: C.lime, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                  ),
                ),
                Row(children: [
                  _tab(Icons.home_outlined, Icons.home_rounded, 'Home', index == 1, () => onTab(1)),
                  _tab(Icons.forum_outlined, Icons.forum_rounded, 'Squads', index == 0, () => onTab(0), badge: squadsBadge > 0),
                  Expanded(child: Center(child: _plus())),
                  if (onExplore != null) _tab(Icons.explore_outlined, Icons.explore, 'Explore', false, onExplore!),
                  _tab(Icons.person_outline_rounded, Icons.person_rounded, 'Me', index == 2, () => onTab(2)),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _plus() => Semantics(
        button: true,
        label: 'Create',
        child: Pressable(
          onTap: onPlus,
          child: Container(
            width: 50,
            height: 42,
            decoration: BoxDecoration(color: C.blue, borderRadius: BorderRadius.circular(13)),
            child: AnimatedRotation(
              turns: plusOpen ? .125 : 0,
              duration: Motion.s.d(320),
              curve: Motion.s.springy ? Curves.easeOutBack : Curves.easeOut,
              child: const Icon(Icons.add_rounded, color: Colors.white, size: 27),
            ),
          ),
        ),
      );

  Widget _tab(IconData icon, IconData filled, String label, bool on, VoidCallback onTap, {bool badge = false}) => Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: tr(label),
          excludeSemantics: true,
          child: Pressable(
            onTap: onTap,
            child: Container(
              color: Colors.transparent, // the whole slot is tappable, not just the icon
              height: 66,
              padding: const EdgeInsets.only(bottom: 6),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Stack(clipBehavior: Clip.none, children: [
                  Icon(on ? filled : icon, size: 24, color: on ? Colors.white : const Color(0xFFB6BAC5)),
                  if (badge)
                    const Positioned(
                      right: -4,
                      top: -2,
                      child: PopIn(child: SizedBox(width: 9, height: 9, child: DecoratedBox(decoration: BoxDecoration(color: C.spark, shape: BoxShape.circle)))),
                    ),
                ]),
                const SizedBox(height: 3),
                Text(tr(label), maxLines: 1, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: on ? Colors.white : const Color(0xFFB6BAC5))),
              ]),
            ),
          ),
        ),
      );
}
