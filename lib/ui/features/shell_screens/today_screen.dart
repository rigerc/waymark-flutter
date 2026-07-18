part of '../shell_screens.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  var mood = 4;
  var _showWeeklyRecap = true;

  Future<void> _deleteEntry(String entryId) async {
    if (!await _confirmAction(
      context,
      'Delete entry',
      'Delete this entry? This cannot be undone.',
    )) {
      return;
    }
    if (!mounted) return;
    await context.read<AppDependencies>().entries.softDelete(entryId);
    if (mounted) await _refreshShellViewModels(context);
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<TodayViewModel>();
    final goalsViewModel = context.watch<GoalsViewModel>();
    final settingsViewModel = context.watch<SettingsViewModel>();
    final recent = viewModel.recent;
    final goals = goalsViewModel.goals;
    final summary = viewModel.summary;
    final hasMood = summary.bestMood > 0;
    return WaymarkScreen(
      title: 'Home',
      showHeader: false,
      children: [
        WaymarkCard(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'How are you feeling?',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 20),
              MoodPicker(
                value: mood,
                iconSet: settingsViewModel.pref('mood_icon_set'),
                onChanged: (value) => setState(() => mood = value),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: viewModel.loggingMood
                    ? null
                    : () => viewModel.logMood(mood),
                icon: viewModel.loggingMood
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_reaction_outlined),
                label: Text(
                  viewModel.loggingMood ? 'Saving mood…' : 'Log this mood',
                ),
              ),
              if (viewModel.moodLogMessage case final message?) ...[
                const SizedBox(height: 12),
                Semantics(liveRegion: true, child: Text(message)),
              ],
            ],
          ),
        ),
        if (_showWeeklyRecap) ...[
          SectionTitle(
            'Last 7 days',
            trailing: IconButton(
              tooltip: 'Dismiss weekly recap',
              onPressed: () => setState(() => _showWeeklyRecap = false),
              icon: const Icon(Icons.close),
            ),
          ),
          WaymarkCard(
            semanticLabel: 'Weekly recap',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.auto_awesome,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'A gentler rhythm',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  summary.totalEntries == 0
                      ? 'Start with one check-in and Waymark will build the pattern.'
                      : hasMood
                      ? 'You checked in ${summary.totalEntries} times in the last 7 days and your average mood was ${summary.averageMood.toStringAsFixed(1)}.'
                      : 'You checked in ${summary.totalEntries} times in the last 7 days. Add a mood to see an average.',
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Pill(
                      icon: Icons.trending_up,
                      text: hasMood
                          ? '${summary.averageMood.toStringAsFixed(1)} average'
                          : '— average',
                    ),
                    _Pill(
                      icon: Icons.auto_awesome_outlined,
                      text: hasMood
                          ? '${moods[summary.bestMood - 1].label} best mood'
                          : '— best mood',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (goals.isNotEmpty) ...[
          const SectionTitle('Goals this week'),
          for (final goal in goals.take(2)) ...[
            GoalPreview(
              title: goal.title,
              progress: (goal.completionsThisWeek / goal.frequencyPerWeek)
                  .clamp(0.0, 1.0)
                  .toDouble(),
              detail:
                  '${goal.completionsThisWeek} of ${goal.frequencyPerWeek} this week',
              streak: goal.isActivityLinked
                  ? '${goal.streak} day streak · ${goal.activityOptionNames.join(', ')}'
                  : '${goal.streak} day streak',
              icon: Icons.flag_outlined,
              onToggle: goal.isActivityLinked
                  ? null
                  : () => goalsViewModel.toggle(goal.id),
            ),
            const SizedBox(height: 12),
          ],
        ],
        SectionTitle(_monthYear(todayKey())),
        if (recent.isEmpty)
          const EmptyState(
            icon: Icons.explore_outlined,
            title: 'Start your first day',
            message: 'Log a mood or write a waymark.',
          )
        else
          for (final entry in recent) ...[
            EntryPreview(
              title: entry.title ?? entry.moodLabel ?? 'Waymark',
              excerpt: entry.content,
              mood: entry.moodScore ?? 3,
              date: entry.dateKey,
              occurredAt: entry.occurredAt,
              entryId: entry.id,
              isImportant: entry.isImportant,
              importantReason: entry.importantReason,
              selectedOptions: entry.selectedOptions,
              sliderValues: entry.sliderValues,
              moodLogs: entry.moodLogs,
              promptAnswers: entry.promptAnswers,
              photos: entry.photos,
              weatherTempC: entry.weatherTempC,
              weatherCondition: entry.weatherCondition,
              health: entry.health,
              moodIconSet: settingsViewModel.pref('mood_icon_set'),
              onDelete: () => _deleteEntry(entry.id),
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }
}
