import 'package:flutter/material.dart';

import '../core/api.dart';
import '../motion/effects.dart';
import '../widgets/common.dart';
import 'dump_screen.dart';
import 'money_view.dart';
import 'plan_screen.dart';
import 'post_detail_screen.dart';
import 'profile_screen.dart';
import 'squad_screen.dart';

/// Opens the right screen for a notification's `data` (e.g. {"screen": "plan", "plan_id": 4}).
Future<void> openTarget(BuildContext context, Map<String, dynamic> data) async {
  final screen = data['screen'];
  try {
    switch (screen) {
      case 'profile':
        await push(context, ProfileScreen(username: data['username'] as String));
      case 'post':
        await push(context, PostDetailScreen(postId: data['post_id'] as int));
      case 'plan':
        await push(context, PlanScreen(planId: data['plan_id'] as int));
      case 'dump':
        final plan = Map<String, dynamic>.from(await Api.get('/plans/${data['plan_id']}') as Map);
        if (context.mounted) await push(context, DumpScreen(plan: plan));
      case 'squad' || 'chat':
        await push(context, SquadScreen(squadId: data['squad_id'] as int, initialTab: data['tab'] as int? ?? 0));
      case 'money':
        await push(context, MoneyScreen(squadId: data['squad_id'] as int));
    }
  } catch (e) {
    if (context.mounted) toast(context, e);
  }
}
