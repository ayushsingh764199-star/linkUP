import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:linkup/main.dart' as app;
import 'package:linkup/core/session.dart';
import 'package:linkup/screens/squad_screen.dart';
import 'package:linkup/screens/plan_screen.dart';
import 'package:linkup/screens/wrapped_screen.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('tour', (t) async {
    final errors = <String>[];
    final old = FlutterError.onError;
    app.main();
    await t.pump(const Duration(seconds: 5));
    FlutterError.onError = (d) { errors.add(d.toString().split('\n').take(6).join(' | ')); };
    Future<void> shot(String n, [int s = 3]) async {
      for (var i = 0; i < s * 4; i++) { await t.pump(const Duration(milliseconds: 250)); }
      debugPrint('SHOT $n');
      for (var i = 0; i < 12; i++) { await t.pump(const Duration(milliseconds: 250)); }
    }
    await shot('intro', 1);
    if (find.text('Skip').evaluate().isNotEmpty) await t.tap(find.text('Skip'));
    await shot('login');
    await t.ensureVisible(find.text('Try the demo'));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Try the demo'));
    await shot('home', 5);
    await t.drag(find.byType(Scrollable).first, const Offset(0, -700), warnIfMissed: false);
    await shot('feed');
    final nav = Session.navigatorKey.currentState!;
    Future<void> open(String n, Widget w, [int s = 4]) async {
      nav.push(MaterialPageRoute(builder: (_) => w));
      await shot(n, s);
      if (n == 'chat') {
        await t.enterText(find.byType(TextField).last, 'hey');
        await t.testTextInput.receiveAction(TextInputAction.send);
        await t.pump(const Duration(milliseconds: 500));
        if (find.byIcon(Icons.arrow_upward_rounded).evaluate().isNotEmpty) await t.tap(find.byIcon(Icons.arrow_upward_rounded));
        if (find.byIcon(Icons.send_rounded).evaluate().isNotEmpty) await t.tap(find.byIcon(Icons.send_rounded));
        await shot('chat-reply', 5);
      }
      nav.pop();
      await t.pump(const Duration(seconds: 1));
    }
    await open('chat', const SquadScreen(squadId: 1));
    await open('plans', const SquadScreen(squadId: 1, initialTab: 1));
    await open('money', const SquadScreen(squadId: 1, initialTab: 2));
    await open('fun', const SquadScreen(squadId: 1, initialTab: 3));
    await open('plan', const PlanScreen(planId: 1));
    await open('wrapped', const WrappedScreen(squadId: 1));
    FlutterError.onError = old;
    debugPrint('ERRORS ${errors.length}: ${errors.join('\n')}');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
