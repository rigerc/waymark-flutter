part of '../shell_screens.dart';

class JournalScreen extends StatelessWidget {
  const JournalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<JournalViewModel>();
    final entries = viewModel.entries;
    final selectedMonth = viewModel.selectedMonth;
    return WaymarkScreen(
      title: 'Journal',
      showHeader: false,
      children: [
        _MonthNavigator(
          month: selectedMonth,
          onPrevious: viewModel.previousMonth,
          onNext: viewModel.canGoNext ? viewModel.nextMonth : null,
        ),
        const SizedBox(height: 12),
        TextField(
          onChanged: viewModel.search,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search your words',
            semanticCounterText: 'Search journal entries',
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            FilterChip(
              label: const Text('All'),
              selected: !viewModel.importantOnly,
              onSelected: (_) => viewModel.setImportantOnly(false),
            ),
            FilterChip(
              label: const Text('Important'),
              selected: viewModel.importantOnly,
              onSelected: (_) => viewModel.setImportantOnly(true),
            ),
          ],
        ),
        if (entries.isEmpty)
          EmptyState(
            icon: Icons.menu_book_outlined,
            title: 'No entries',
            message: 'No waymarks in ${_monthYear(dateKey(selectedMonth))}.',
          )
        else
          for (final entry in entries) ...[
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
              onDelete: () async {
                if (!await _confirmAction(
                  context,
                  'Delete entry',
                  'Delete this entry? This cannot be undone.',
                )) {
                  return;
                }
                await viewModel.delete(entry.id);
                if (context.mounted) await _refreshShellViewModels(context);
              },
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }
}
