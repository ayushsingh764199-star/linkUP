import 'package:flutter/widgets.dart';

import 'prefs.dart';

/// Colours and language aren't inherited widgets, so when the theme or language changes
/// this tells every widget below it to draw again (screens keep their state).
class Redraw extends StatefulWidget {
  final WidgetBuilder builder;
  const Redraw({super.key, required this.builder});
  @override
  State<Redraw> createState() => _RedrawState();
}

class _RedrawState extends State<Redraw> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Prefs.version.addListener(_all);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Prefs.version.removeListener(_all);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (Prefs.mode == 'system') _all();
  }

  void _all() {
    if (!mounted) return;
    setState(() {});
    void again(Element e) {
      e.markNeedsBuild();
      e.visitChildren(again);
    }

    (context as Element).visitChildren(again);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
