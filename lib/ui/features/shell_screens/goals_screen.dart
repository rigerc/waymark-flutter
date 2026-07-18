part of '../shell_screens.dart';

class GoalsScreen extends StatelessWidget {
  const GoalsScreen({super.key});

  Future<void> _editGoal(
    BuildContext context,
    GoalsViewModel viewModel, [
    Goal? goal,
  ]) async {
    final titleController = TextEditingController(text: goal?.title ?? '');
    final descriptionController = TextEditingController(
      text: goal?.description ?? '',
    );
    var frequency = goal?.frequencyPerWeek ?? 3;
    final selectedOptions = {...goal?.activityOptionIds ?? const <String>[]};
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(goal == null ? 'New goal' : 'Edit goal'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleController,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Goal title'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descriptionController,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: frequency,
                  decoration: const InputDecoration(
                    labelText: 'Times per week',
                  ),
                  items: [
                    for (var value = 1; value <= 7; value++)
                      DropdownMenuItem(value: value, child: Text('$value')),
                  ],
                  onChanged: (value) => setState(() => frequency = value ?? 3),
                ),
                const SizedBox(height: 16),
                Text(
                  'Link to activities',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in viewModel.linkOptions)
                      FilterChip(
                        label: Text(option.name),
                        selected: selectedOptions.contains(option.id),
                        onSelected: (selected) {
                          setState(() {
                            if (selected) {
                              selectedOptions.add(option.id);
                            } else {
                              selectedOptions.remove(option.id);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(goal == null ? 'Create' : 'Save'),
            ),
          ],
        ),
      ),
    );
    final title = titleController.text.trim();
    final description = descriptionController.text.trim();
    titleController.dispose();
    descriptionController.dispose();
    if (!context.mounted || saved != true || title.isEmpty) return;
    final today = context.read<TodayViewModel>();
    await viewModel.save(
      id: goal?.id,
      title: title,
      description: description.isEmpty ? null : description,
      frequency: frequency,
      options: selectedOptions.toList(),
    );
    await today.load();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<GoalsViewModel>();
    final goals = viewModel.goals;
    return WaymarkScreen(
      title: 'Goals',
      subtitle: 'Gentle intentions, measured one week at a time.',
      children: [
        if (goals.isNotEmpty) ...[
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: () => _editGoal(context, viewModel),
              icon: const Icon(Icons.add),
              label: const Text('Add goal'),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (goals.isEmpty)
          EmptyState(
            icon: Icons.flag_outlined,
            title: 'Choose a gentle intention',
            message: 'Set a weekly goal and notice how it shapes your days.',
            action: FilledButton(
              onPressed: () => _editGoal(context, viewModel),
              child: const Text('Add a goal'),
            ),
          )
        else
          for (final goal in goals) ...[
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
              onEdit: () => _editGoal(context, viewModel, goal),
              onToggle: goal.isActivityLinked
                  ? null
                  : () => viewModel.toggle(goal.id),
              onDelete: () async {
                final today = context.read<TodayViewModel>();
                await viewModel.delete(goal.id);
                await today.load();
              },
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }
}
