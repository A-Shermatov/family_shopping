import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../circles/circle_screen.dart';
import '../circles/circles_data.dart';
import '../expenses/reports_screen.dart';
import '../items/shared_list_screen.dart';
import '../personal/my_report_screen.dart';
import '../personal/personal_home_screen.dart';
import '../personal/personal_more_screen.dart';

bool _personal(WidgetRef ref) => ref.watch(currentCircleProvider).valueOrNull?.isPersonal ?? false;

/// First tab: the shared list, or «Обзор» in «Моё».
class HomeTabRoot extends ConsumerWidget {
  const HomeTabRoot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _personal(ref) ? const PersonalHomeScreen() : const SharedListScreen();
}

class ReportsTabRoot extends ConsumerWidget {
  const ReportsTabRoot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _personal(ref) ? const MyReportScreen() : const ReportsScreen();
}

class CircleTabRoot extends ConsumerWidget {
  const CircleTabRoot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _personal(ref) ? const PersonalMoreScreen() : const CircleScreen();
}
