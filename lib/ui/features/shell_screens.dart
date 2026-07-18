import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/app_dependencies.dart';
import '../../app/constants.dart';
import '../../data/database/date_utils.dart';
import '../../data/repositories/analytics_repository.dart';
import '../../data/repositories/entry_repository.dart';
import '../../domain/models/models.dart';
import '../core/visual_assets.dart';
import '../core/waymark_theme.dart';
import '../core/widgets.dart';
import 'view_models.dart';

part 'shell_screens/today_screen.dart';
part 'shell_screens/journal_screen.dart';
part 'shell_screens/entry_editor_screen.dart';
part 'shell_screens/goals_screen.dart';
part 'shell_screens/insights_screen.dart';
part 'shell_screens/settings_screen.dart';
part 'shell_screens/preview_widgets.dart';

String _monthYear(String key) {
  final date = DateTime.parse(key);
  return '${_month(date.month)} ${date.year}';
}

Future<bool> _confirmAction(
  BuildContext context,
  String title,
  String message,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;

Future<void> _refreshShellViewModels(BuildContext context) => Future.wait([
  context.read<TodayViewModel>().load(),
  context.read<JournalViewModel>().load(),
  context.read<GoalsViewModel>().load(),
  context.read<InsightsViewModel>().load(),
]);

class _MonthNavigator extends StatelessWidget {
  const _MonthNavigator({
    required this.month,
    required this.onPrevious,
    this.onNext,
  });

  final DateTime month;
  final VoidCallback onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Previous month',
        onPressed: onPrevious,
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: Text(
          _monthYear(dateKey(month)),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
      IconButton(
        tooltip: 'Next month',
        onPressed: onNext,
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}
