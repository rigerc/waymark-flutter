part of '../shell_screens.dart';

class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<InsightsViewModel>();
    final loading = vm.loading;
    final hasData = vm.overview.totalEntries > 0;
    return WaymarkScreen(
      title: 'Insights',
      actions: [
        if (loading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
      ],
      children: [
        _MonthNavigator(
          month: vm.selectedMonth,
          onPrevious: vm.previousMonth,
          onNext: vm.canGoNext ? vm.nextMonth : null,
        ),
        const SizedBox(height: 12),
        if (vm.error case final error?)
          WaymarkCard(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Text(error),
          )
        else if (loading && !hasData)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 64),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (!hasData)
          const EmptyState(
            icon: Icons.insights_outlined,
            title: 'No statistics available',
            message: 'Log a mood to start noticing patterns over time.',
          )
        else ...[
          _InsightsOverview(viewModel: vm),
          if (vm.monthly.isNotEmpty) ...[
            const SectionTitle('Entries by month'),
            _MonthlySummaryCard(summaries: vm.monthly),
          ],
          const SectionTitle('Mood trend'),
          WaymarkCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _MoodTrendChart(points: vm.trend),
                const SizedBox(height: 16),
                _MoodLegend(iconSet: vm.moodIconSetId),
              ],
            ),
          ),
          const SectionTitle('Mood distribution'),
          WaymarkCard(
            child: _MoodDistributionPie(
              distribution: vm.distribution,
              iconSet: vm.moodIconSetId,
            ),
          ),
          if (!vm.digest.isEmpty) ...[
            const SectionTitle('This week, at a glance'),
            _WeeklyDigestCard(digest: vm.digest),
          ],
          if (vm.factors.isNotEmpty) ...[
            const SectionTitle('Activities associated with your mood'),
            _ActivityAssociationsCard(viewModel: vm),
          ],
          const SectionTitle('Mood calendar'),
          _MoodCalendar(
            month: vm.selectedMonth,
            moodsByDate: {for (final day in vm.calendar) day.date: day.mood},
            iconSet: vm.moodIconSetId,
          ),
        ],
      ],
    );
  }
}

class _MoodDistributionPie extends StatelessWidget {
  const _MoodDistributionPie({
    required this.distribution,
    required this.iconSet,
  });

  final Map<int, int> distribution;
  final String iconSet;

  @override
  Widget build(BuildContext context) {
    final total = distribution.values.fold<int>(0, (sum, value) => sum + value);
    if (total == 0) {
      return Semantics(
        label: 'Mood distribution: no mood data',
        child: const Text('No mood data for this month.'),
      );
    }
    final summary = moods
        .map((mood) => '${mood.label}: ${distribution[mood.score] ?? 0}')
        .join(', ');
    final colors = context.waymarkColors.moods;
    final chart = SizedBox.square(
      dimension: 190,
      child: PieChart(
        PieChartData(
          centerSpaceRadius: 34,
          sectionsSpace: 2,
          sections: [
            for (final mood in moods)
              if ((distribution[mood.score] ?? 0) > 0)
                PieChartSectionData(
                  value: (distribution[mood.score] ?? 0).toDouble(),
                  color: colors[mood.score - 1],
                  radius: 58,
                  title:
                      '${((distribution[mood.score] ?? 0) * 100 / total).round()}%',
                  titleStyle: TextStyle(
                    color: waymarkForeground(colors[mood.score - 1]),
                    fontWeight: FontWeight.w800,
                  ),
                ),
          ],
        ),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 250),
      ),
    );
    final legend = Column(
      children: [
        for (final mood in moods)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Icon(
                  moodIcon(iconSet, mood.score),
                  size: 18,
                  color: colors[mood.score - 1],
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(mood.label)),
                Text(
                  '${distribution[mood.score] ?? 0} · ${((distribution[mood.score] ?? 0) * 100 / total).round()}%',
                ),
              ],
            ),
          ),
      ],
    );
    return Semantics(
      image: true,
      label: 'Mood distribution with $total entries. $summary',
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 440
              ? Column(children: [chart, const SizedBox(height: 12), legend])
              : Row(
                  children: [
                    chart,
                    const SizedBox(width: 24),
                    Expanded(child: legend),
                  ],
                ),
        ),
      ),
    );
  }
}

class _MonthlySummaryCard extends StatelessWidget {
  const _MonthlySummaryCard({required this.summaries});
  final List<MonthlySummary> summaries;

  @override
  Widget build(BuildContext context) => WaymarkCard(
    child: Column(
      children: [
        for (var index = 0; index < summaries.length; index++) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  _monthYear('${summaries[index].month}-01'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '${summaries[index].entryCount} ${summaries[index].entryCount == 1 ? 'entry' : 'entries'}\n'
                '${summaries[index].averageMood?.toStringAsFixed(1) ?? '—'} average mood',
                textAlign: TextAlign.end,
              ),
            ],
          ),
          if (index < summaries.length - 1) const Divider(height: 24),
        ],
      ],
    ),
  );
}

class _InsightsOverview extends StatelessWidget {
  const _InsightsOverview({required this.viewModel});
  final InsightsViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final highestCount = viewModel.distribution.values.fold<int>(
      0,
      (highest, count) => max(highest, count),
    );
    final mostLoggedMood = highestCount == 0
        ? '—'
        : moods
              .where(
                (mood) => viewModel.distribution[mood.score] == highestCount,
              )
              .map((mood) => mood.label)
              .join(' / ');
    final cards = [
      (
        'Total entries',
        '${viewModel.overview.totalEntries}',
        Icons.book_outlined,
        null,
      ),
      (
        'Average mood',
        viewModel.overview.moodDays == 0
            ? '—'
            : viewModel.overview.averageMood.toStringAsFixed(1),
        Icons.favorite_outline,
        viewModel.recentMoodComparison,
      ),
      (
        'Logging streak',
        viewModel.streakEnabled
            ? '${viewModel.overview.currentStreak}'
            : 'Hidden',
        Icons.local_fire_department_outlined,
        null,
      ),
      ('Most logged mood', mostLoggedMood, Icons.auto_awesome_outlined, null),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 680 ? 4 : 2;
        final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final card in cards)
              SizedBox(
                width: width,
                child: _OverviewCard(
                  label: card.$1,
                  value: card.$2,
                  icon: card.$3,
                  helper: card.$4,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({
    required this.label,
    required this.value,
    required this.icon,
    this.helper,
  });
  final String label;
  final String value;
  final IconData icon;
  final String? helper;

  @override
  Widget build(BuildContext context) => WaymarkCard(
    semanticLabel: '$label: $value${helper == null ? '' : ', $helper'}',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 12),
        Text(value, style: Theme.of(context).textTheme.headlineMedium),
        Text(label, style: Theme.of(context).textTheme.bodyMedium),
        if (helper != null) ...[
          const SizedBox(height: 6),
          Text(
            helper!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    ),
  );
}

class _MoodTrendChart extends StatelessWidget {
  const _MoodTrendChart({required this.points});
  final List<TrendPoint> points;

  @override
  Widget build(BuildContext context) {
    final averages = movingAverage(points);
    final primary = Theme.of(context).colorScheme.primary;
    final secondary = Theme.of(context).colorScheme.error;
    final labelEvery = points.length <= 7
        ? 1
        : points.length <= 30
        ? 7
        : 30;
    final accessibleValues = [
      for (var index = 0; index < points.length; index++)
        '${points[index].date}: ${points[index].mood == null ? 'no entry' : 'mood ${points[index].mood!.toStringAsFixed(1)}'}, 7-day average ${averages[index]?.toStringAsFixed(1) ?? 'unavailable'}',
    ].join('; ');
    return Semantics(
      image: true,
      label:
          '${points.length} day mood trend with seven day average. $accessibleValues',
      child: SizedBox(
        height: 260,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: max(1, points.length - 1).toDouble(),
            minY: .5,
            maxY: 5.5,
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: 1,
              getDrawingHorizontalLine: (_) => FlLine(
                color: Theme.of(context).dividerColor.withValues(alpha: .35),
                strokeWidth: 1,
              ),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: 1,
                  reservedSize: 24,
                  getTitlesWidget: (value, _) {
                    final index = value.round() - 1;
                    return index < 0 || index >= moods.length
                        ? const SizedBox.shrink()
                        : Text(moods[index].label.substring(0, 1));
                  },
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: labelEvery.toDouble(),
                  reservedSize: 28,
                  getTitlesWidget: (value, _) {
                    final index = value.round();
                    if (index < 0 || index >= points.length) {
                      return const SizedBox.shrink();
                    }
                    final date = DateTime.parse(points[index].date);
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('${date.month}/${date.day}'),
                    );
                  },
                ),
              ),
            ),
            lineTouchData: const LineTouchData(enabled: true),
            lineBarsData: [
              LineChartBarData(
                spots: [
                  for (var i = 0; i < points.length; i++)
                    points[i].mood == null
                        ? FlSpot.nullSpot
                        : FlSpot(i.toDouble(), points[i].mood!),
                ],
                color: primary,
                barWidth: 3,
                isCurved: true,
                preventCurveOverShooting: true,
                dotData: const FlDotData(show: true),
              ),
              LineChartBarData(
                spots: [
                  for (var i = 0; i < averages.length; i++)
                    if (averages[i] != null) FlSpot(i.toDouble(), averages[i]!),
                ],
                color: secondary,
                barWidth: 2,
                dashArray: const [6, 6],
                dotData: const FlDotData(show: false),
              ),
            ],
          ),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 250),
        ),
      ),
    );
  }
}

class _MoodLegend extends StatelessWidget {
  const _MoodLegend({required this.iconSet});

  final String iconSet;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 8,
    children: [
      for (final mood in moods)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              moodIcon(iconSet, mood.score),
              size: 16,
              color: context.waymarkColors.moods[mood.score - 1],
            ),
            const SizedBox(width: 4),
            Text(mood.label),
          ],
        ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.show_chart,
            size: 16,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(width: 4),
          const Text('7-day average'),
        ],
      ),
    ],
  );
}

class _WeeklyDigestCard extends StatelessWidget {
  const _WeeklyDigestCard({required this.digest});
  final WeeklyDigest digest;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      if (digest.bestDay case final day?)
        ('Best day', '${_weekday(day.date)} — ${moods[day.mood - 1].label}'),
      if (digest.hardestDay case final day?)
        ('Hardest day', '${_weekday(day.date)} — ${moods[day.mood - 1].label}'),
      if (digest.topActivities.isNotEmpty)
        (
          'Most-logged activities',
          digest.topActivities
              .map((activity) => '${activity.name} (${activity.count})')
              .join(', '),
        ),
      if (digest.trendComparison case final comparison?)
        ('Compared to last week', comparison),
      if (digest.emergingPattern case final pattern?)
        (
          'Worth noticing',
          '“${pattern.name}” has often shown up on days averaging ${pattern.averageMood.toStringAsFixed(2)}',
        ),
    ];
    return WaymarkCard(
      child: Column(
        children: [
          for (var index = 0; index < rows.length; index++) ...[
            _DigestRow(label: rows[index].$1, value: rows[index].$2),
            if (index < rows.length - 1) const Divider(height: 24),
          ],
          const SizedBox(height: 16),
          Text(
            'A quick recap, not a verdict — these are associations meant to spark noticing, not conclusions to act on.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _DigestRow extends StatelessWidget {
  const _DigestRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      const SizedBox(width: 12),
      Expanded(child: Text(value, textAlign: TextAlign.end)),
    ],
  );
}

class _ActivityAssociationsCard extends StatelessWidget {
  const _ActivityAssociationsCard({required this.viewModel});
  final InsightsViewModel viewModel;

  @override
  Widget build(BuildContext context) => WaymarkCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AssociationList(
          heading: 'Often logged on better days',
          factors: viewModel.positiveAssociations.take(5).toList(),
        ),
        const SizedBox(height: 24),
        _AssociationList(
          heading: 'Often logged on harder days',
          factors: viewModel.negativeAssociations.take(5).toList(),
        ),
        const SizedBox(height: 20),
        Text(
          'These are associations, not causes. Patterns only appear after an activity has been logged on at least five days.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

class _AssociationList extends StatelessWidget {
  const _AssociationList({required this.heading, required this.factors});
  final String heading;
  final List<FactorInsight> factors;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(heading, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 10),
      for (final factor in factors)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(child: Text(factor.name)),
              Text(
                '${factor.averageMood.toStringAsFixed(2)} (${factor.count})\n${factor.confidence}',
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
    ],
  );
}

class _MoodCalendar extends StatelessWidget {
  const _MoodCalendar({
    required this.month,
    required this.moodsByDate,
    required this.iconSet,
  });
  final DateTime month;
  final Map<String, int> moodsByDate;
  final String iconSet;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final first = DateTime(month.year, month.month);
    final leading = first.weekday % 7;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final cellCount = ((leading + daysInMonth + 6) ~/ 7) * 7;
    final start = first.subtract(Duration(days: leading));
    const weekdayLabels = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
    return WaymarkCard(
      semanticLabel: 'Mood calendar for ${_month(month.month)} ${month.year}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${_month(month.month)} ${month.year}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.05,
            children: [
              for (final label in weekdayLabels)
                Center(
                  child: Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              for (var offset = 0; offset < cellCount; offset++)
                _CalendarDay(
                  date: start.add(Duration(days: offset)),
                  mood: moodsByDate[dateKey(start.add(Duration(days: offset)))],
                  iconSet: iconSet,
                  currentMonth: month.month,
                  today: today,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CalendarDay extends StatelessWidget {
  const _CalendarDay({
    required this.date,
    required this.mood,
    required this.iconSet,
    required this.currentMonth,
    required this.today,
  });
  final DateTime date;
  final int? mood;
  final String iconSet;
  final int currentMonth;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final isToday = dateKey(date) == dateKey(today);
    final color = mood == null
        ? null
        : context.waymarkColors.moods[(mood! - 1).clamp(0, 4)];
    return Semantics(
      label: mood == null
          ? '${_month(date.month)} ${date.day}, no entry'
          : '${_month(date.month)} ${date.day}, ${moods[mood! - 1].label} mood',
      child: Container(
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: color?.withValues(alpha: .16),
          borderRadius: BorderRadius.circular(10),
          border: isToday
              ? Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2,
                )
              : null,
        ),
        child: Center(
          child: mood == null
              ? Text(
                  '${date.day}',
                  style: TextStyle(
                    color: date.month == currentMonth
                        ? null
                        : Theme.of(
                            context,
                          ).colorScheme.onSurfaceVariant.withValues(alpha: .45),
                  ),
                )
              : Icon(moodIcon(iconSet, mood!), size: 18, color: color),
        ),
      ),
    );
  }
}

String _weekday(String key) {
  const names = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  return names[DateTime.parse(key).weekday - 1];
}

String _month(int month) => const [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
][month - 1];
