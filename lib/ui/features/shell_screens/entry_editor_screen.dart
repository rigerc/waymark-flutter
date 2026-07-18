part of '../shell_screens.dart';

class EntryEditorScreen extends StatefulWidget {
  const EntryEditorScreen({super.key});

  @override
  State<EntryEditorScreen> createState() => _EntryEditorScreenState();
}

class _EntryEditorScreenState extends State<EntryEditorScreen> {
  var mood = 3;
  final title = TextEditingController();
  final content = TextEditingController();
  final importantReason = TextEditingController();
  final selectedOptions = <String>{};
  final sliderValues = <String, int>{};
  final sliderNotes = <String, String>{};
  final promptAnswers = <String, String>{};
  bool important = false;
  bool initialized = false;
  var wizardStep = 0;
  String? dateKey;

  EntryInput _input(EditorViewModel viewModel) => EntryInput(
    dateKey: dateKey ?? viewModel.entry?.dateKey ?? todayKey(),
    title: title.text,
    moodScore: mood,
    content: content.text,
    isImportant: important,
    importantReason: important ? importantReason.text : null,
    weatherTempC: viewModel.weather?.temperatureC,
    weatherCode: viewModel.weather?.code,
    weatherCondition: viewModel.weather?.condition,
    health: viewModel.health,
    selectedOptionIds: selectedOptions.toList(),
    sliderValues: sliderValues,
    sliderNotes: sliderNotes,
    promptAnswers: promptAnswers,
    photoRelativePaths: viewModel.photoRelativePaths,
  );

  Future<void> _refreshShellViewModels() async {
    await Future.wait([
      context.read<TodayViewModel>().load(),
      context.read<JournalViewModel>().load(),
      context.read<GoalsViewModel>().load(),
      context.read<InsightsViewModel>().load(),
    ]);
  }

  Future<void> _saveAndClose(EditorViewModel viewModel) async {
    await viewModel.flush(_input(viewModel));
    if (!mounted) return;
    final today = context.read<TodayViewModel>();
    final journal = context.read<JournalViewModel>();
    final goals = context.read<GoalsViewModel>();
    final insights = context.read<InsightsViewModel>();
    final refreshDelay =
        ModalRoute.of(context)?.reverseTransitionDuration ?? Duration.zero;
    Navigator.pop(context);
    unawaited(() async {
      await Future<void>.delayed(refreshDelay);
      await Future.wait([
        today.load(),
        journal.load(),
        goals.load(),
        insights.load(),
      ]);
    }());
  }

  int _sliderValue(EntryGroup group) =>
      sliderValues[group.id] ?? (group.sliderMin ?? 1);

  String? _sliderLabel(EntryGroup group) {
    if (!sliderValues.containsKey(group.id)) return null;
    final labels = group.sliderLabels;
    if (labels == null || labels.isEmpty) return null;
    final index = (_sliderValue(group) - (group.sliderMin ?? 1))
        .clamp(0, labels.length - 1)
        .toInt();
    return labels[index];
  }

  void _moveStep(int delta) {
    final next = (wizardStep + delta).clamp(0, 3);
    if (next != wizardStep) setState(() => wizardStep = next);
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 300) return;
    _moveStep(velocity < 0 ? 1 : -1);
  }

  @override
  void dispose() {
    title.dispose();
    content.dispose();
    importantReason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<EditorViewModel>();
    if (viewModel.loading && !initialized) {
      return const WaymarkScreen(
        title: 'Capture this moment',
        subtitle: 'Everything is optional. Add only what helps.',
        paddingBottom: 40,
        children: [Center(child: CircularProgressIndicator())],
      );
    }
    if (!initialized) {
      initialized = true;
      dateKey =
          viewModel.entry?.dateKey ?? viewModel.initialDateKey ?? todayKey();
      title.text = viewModel.entry?.title ?? '';
      content.text = viewModel.entry?.content ?? '';
      mood = viewModel.entry?.moodScore ?? 3;
      important = viewModel.entry?.isImportant ?? false;
      importantReason.text = viewModel.entry?.importantReason ?? '';
      selectedOptions.addAll(
        viewModel.entry?.selectedOptions.map((option) => option.id) ??
            const <String>[],
      );
      for (final slider
          in viewModel.entry?.sliderValues ?? const <SliderValue>[]) {
        sliderValues[slider.groupId] = slider.value;
        if (slider.notes != null) sliderNotes[slider.groupId] = slider.notes!;
      }
      for (final answer
          in viewModel.entry?.promptAnswers ?? const <PromptAnswer>[]) {
        promptAnswers[answer.promptId] = answer.answer;
      }
    }
    final groups = viewModel.groups;
    final categoryGroups = groups
        .where((group) => group.type == GroupType.category)
        .toList();
    final sliderGroups = groups
        .where((group) => group.type == GroupType.slider)
        .toList();
    final photoPaths = viewModel.photoRelativePaths;
    final iconOnlySteps =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 20;
    ButtonSegment<int> step(int value, IconData icon, String label) =>
        ButtonSegment(
          value: value,
          icon: iconOnlySteps
              ? Tooltip(
                  message: label,
                  child: Semantics(
                    label: label,
                    child: ExcludeSemantics(child: Icon(icon)),
                  ),
                )
              : Icon(icon),
          label: iconOnlySteps
              ? null
              : Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
        );
    return GestureDetector(
      key: const ValueKey('entry-flow-gesture-area'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: _handleHorizontalDragEnd,
      child: Column(
        children: [
          Expanded(
            child: WaymarkScreen(
              title: 'Capture this moment',
              subtitle: 'Everything is optional. Add only what helps.',
              paddingBottom: 40,
              actions: [
                IconButton(
                  onPressed: () => _saveAndClose(viewModel),
                  tooltip: 'Save and close',
                  icon: const Icon(Icons.done),
                ),
              ],
              children: [
                if (viewModel.error != null) ...[
                  WaymarkCard(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Text(viewModel.error!),
                  ),
                  const SizedBox(height: 12),
                ],
                SegmentedButton<int>(
                  expandedInsets: EdgeInsets.zero,
                  segments: [
                    step(0, Icons.edit_outlined, 'Basics'),
                    step(1, Icons.category_outlined, 'Activities'),
                    step(2, Icons.tune_outlined, 'Sliders'),
                    step(3, Icons.auto_awesome_outlined, 'Reflect'),
                  ],
                  selected: {wizardStep},
                  onSelectionChanged: (value) =>
                      setState(() => wizardStep = value.single),
                ),
                const SizedBox(height: 20),
                if (wizardStep == 0) ...[
                  WaymarkCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Mood',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 16),
                        MoodPicker(
                          value: mood,
                          iconSet: viewModel.moodIconSet,
                          onChanged: (value) {
                            setState(() => mood = value);
                            viewModel.scheduleSave(_input(viewModel));
                          },
                        ),
                      ],
                    ),
                  ),
                  const SectionTitle('Journal'),
                  TextField(
                    controller: title,
                    onChanged: (_) => viewModel.scheduleSave(_input(viewModel)),
                    decoration: const InputDecoration(
                      labelText: 'Title',
                      hintText: 'Give this moment a name',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: content,
                    onChanged: (_) => viewModel.scheduleSave(_input(viewModel)),
                    minLines: 6,
                    maxLines: 12,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: 'What happened?',
                      hintText: viewModel.journalPlaceholderText,
                      alignLabelWithHint: true,
                    ),
                  ),
                  if (viewModel.healthEnabled) ...[
                    const SectionTitle('Activity'),
                    WaymarkCard(
                      child: viewModel.health != null
                          ? Wrap(
                              spacing: 16,
                              runSpacing: 8,
                              children: [
                                if (viewModel.health!.steps != null)
                                  Text('${viewModel.health!.steps} steps'),
                                if (viewModel.health!.activeCalories != null)
                                  Text(
                                    '${viewModel.health!.activeCalories!.round()} kcal active',
                                  ),
                                if (viewModel.health!.distanceMeters != null)
                                  Text(
                                    '${(viewModel.health!.distanceMeters! / 1000).toStringAsFixed(1)} km',
                                  ),
                                if (viewModel.health!.workouts > 0)
                                  Text(
                                    '${viewModel.health!.workouts} workout${viewModel.health!.workouts == 1 ? '' : 's'}',
                                  ),
                              ],
                            )
                          : const Text(
                              'No health data available for this day.',
                            ),
                    ),
                  ],
                  if (viewModel.weatherEnabled &&
                      viewModel.weather != null) ...[
                    const SectionTitle('Weather'),
                    WaymarkCard(
                      child: Row(
                        children: [
                          const Icon(Icons.cloud_outlined),
                          const SizedBox(width: 12),
                          Text(
                            '${viewModel.weather!.temperatureC.round()}°C · ${viewModel.weather!.condition}',
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (viewModel.contextMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(viewModel.contextMessage!),
                    ),
                ],
                if (wizardStep == 1) ...[
                  if (categoryGroups.isEmpty)
                    const EmptyState(
                      icon: Icons.category_outlined,
                      title: 'No activities configured',
                      message:
                          'Add activity groups in Settings to use them here.',
                    ),
                  for (final group in categoryGroups) ...[
                    SectionTitle(
                      group.name,
                      trailing: Icon(
                        waymarkIcon(group.icon),
                        color: waymarkColor(
                          group.color,
                          Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final option in group.options)
                          FilterChip(
                            avatar: Icon(
                              waymarkIcon(option.icon),
                              size: 18,
                              color: waymarkColor(
                                group.color,
                                Theme.of(context).colorScheme.primary,
                              ),
                            ),
                            label: Text(option.name),
                            selected: selectedOptions.contains(option.id),
                            selectedColor: waymarkColor(
                              group.color,
                              Theme.of(context).colorScheme.primary,
                            ).withValues(alpha: .18),
                            onSelected: (selected) {
                              setState(() {
                                if (selected) {
                                  selectedOptions.add(option.id);
                                } else {
                                  selectedOptions.remove(option.id);
                                }
                              });
                              viewModel.scheduleSave(_input(viewModel));
                            },
                          ),
                      ],
                    ),
                  ],
                ],
                if (wizardStep == 2) ...[
                  if (sliderGroups.isEmpty)
                    const EmptyState(
                      icon: Icons.tune_outlined,
                      title: 'No sliders configured',
                      message:
                          'Add custom sliders in Settings to use them here.',
                    ),
                  for (final group in sliderGroups) ...[
                    SectionTitle(group.name),
                    WaymarkCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            group.description ??
                                'Rate ${group.name.toLowerCase()}.',
                            style: TextStyle(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  sliderValues.containsKey(group.id)
                                      ? '${_sliderValue(group)}${_sliderLabel(group) == null ? '' : ' · ${_sliderLabel(group)}'}'
                                      : 'Not set — move the slider to record',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ),
                              if (sliderValues.containsKey(group.id))
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      sliderValues.remove(group.id);
                                      sliderNotes.remove(group.id);
                                    });
                                    viewModel.scheduleSave(_input(viewModel));
                                  },
                                  child: const Text('Clear'),
                                ),
                            ],
                          ),
                          Semantics(
                            label: '${group.name} slider',
                            child: Slider(
                              value: _sliderValue(group).toDouble(),
                              min: (group.sliderMin ?? 1).toDouble(),
                              max: (group.sliderMax ?? 5).toDouble(),
                              divisions:
                                  (group.sliderMax ?? 5) -
                                  (group.sliderMin ?? 1),
                              label: _sliderLabel(group),
                              activeColor: waymarkColor(
                                group.color,
                                Theme.of(context).colorScheme.primary,
                              ),
                              onChanged: (value) {
                                setState(
                                  () => sliderValues[group.id] = value.round(),
                                );
                                viewModel.scheduleSave(_input(viewModel));
                              },
                            ),
                          ),
                          if (sliderValues.containsKey(group.id)) ...[
                            const SizedBox(height: 12),
                            TextFormField(
                              initialValue: sliderNotes[group.id] ?? '',
                              onChanged: (value) {
                                sliderNotes[group.id] = value;
                                viewModel.scheduleSave(_input(viewModel));
                              },
                              decoration: InputDecoration(
                                labelText: '${group.name} note',
                                hintText: 'Anything worth remembering?',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
                if (wizardStep == 3) ...[
                  if (viewModel.prompts.isNotEmpty) ...[
                    const SectionTitle('Prompt'),
                    for (final prompt in viewModel.prompts) ...[
                      TextFormField(
                        initialValue: promptAnswers[prompt.id] ?? '',
                        minLines: 2,
                        maxLines: 4,
                        onChanged: (value) {
                          promptAnswers[prompt.id] = value;
                          viewModel.scheduleSave(_input(viewModel));
                        },
                        decoration: InputDecoration(
                          labelText: prompt.question,
                          alignLabelWithHint: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                  const SectionTitle('Photos'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          await viewModel.attachPhoto();
                          await viewModel.flush(_input(viewModel));
                          await _refreshShellViewModels();
                        },
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Library'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await viewModel.attachPhoto(camera: true);
                          await viewModel.flush(_input(viewModel));
                          await _refreshShellViewModels();
                        },
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: const Text('Camera'),
                      ),
                    ],
                  ),
                  if (photoPaths.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text('No photos attached yet.'),
                    )
                  else ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final photo in photoPaths)
                          FutureBuilder<String>(
                            future: viewModel.photoPath(photo),
                            builder: (context, snapshot) => SizedBox(
                              width: 132,
                              child: Column(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(16),
                                    child: snapshot.hasData
                                        ? Image.file(
                                            File(snapshot.data!),
                                            width: 132,
                                            height: 100,
                                            cacheWidth:
                                                (132 *
                                                        MediaQuery.devicePixelRatioOf(
                                                          context,
                                                        ))
                                                    .round(),
                                            cacheHeight:
                                                (100 *
                                                        MediaQuery.devicePixelRatioOf(
                                                          context,
                                                        ))
                                                    .round(),
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) =>
                                                const SizedBox(
                                                  width: 132,
                                                  height: 100,
                                                  child: Icon(
                                                    Icons.broken_image_outlined,
                                                  ),
                                                ),
                                          )
                                        : const SizedBox(
                                            width: 132,
                                            height: 100,
                                            child: Center(
                                              child:
                                                  CircularProgressIndicator(),
                                            ),
                                          ),
                                  ),
                                  IconButton(
                                    tooltip: 'Remove photo',
                                    onPressed: () async {
                                      await viewModel.removePhoto(photo);
                                      await viewModel.flush(_input(viewModel));
                                      await _refreshShellViewModels();
                                    },
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SectionTitle('Remember this'),
                  SwitchListTile.adaptive(
                    value: important,
                    onChanged: (value) {
                      setState(() => important = value);
                      viewModel.scheduleSave(_input(viewModel));
                    },
                    title: const Text('Mark as important'),
                    subtitle: const Text('Keep this day easy to find later'),
                    contentPadding: EdgeInsets.zero,
                  ),
                  if (important) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: importantReason,
                      onChanged: (_) =>
                          viewModel.scheduleSave(_input(viewModel)),
                      decoration: const InputDecoration(
                        labelText: 'Why is this day important?',
                        hintText: 'A milestone, turning point, or memory',
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border(
                top: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
            child: SafeArea(
              key: const ValueKey('entry-flow-navigation'),
              top: false,
              minimum: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Row(
                    children: [
                      if (wizardStep > 0)
                        if (iconOnlySteps)
                          IconButton.outlined(
                            onPressed: () => _moveStep(-1),
                            tooltip: 'Back',
                            icon: const Icon(Icons.arrow_back),
                          )
                        else
                          OutlinedButton.icon(
                            onPressed: () => _moveStep(-1),
                            icon: const Icon(Icons.arrow_back),
                            label: const Text('Back'),
                          ),
                      const Spacer(),
                      if (wizardStep < 3)
                        if (iconOnlySteps)
                          IconButton.filled(
                            onPressed: () => _moveStep(1),
                            tooltip: 'Continue',
                            icon: const Icon(Icons.arrow_forward),
                          )
                        else
                          FilledButton.icon(
                            onPressed: () => _moveStep(1),
                            icon: const Icon(Icons.arrow_forward),
                            label: const Text('Continue'),
                          )
                      else if (iconOnlySteps)
                        IconButton.filled(
                          onPressed: () => _saveAndClose(viewModel),
                          tooltip: 'Save waymark',
                          icon: const Icon(Icons.check),
                        )
                      else
                        FilledButton.icon(
                          onPressed: () => _saveAndClose(viewModel),
                          icon: const Icon(Icons.check),
                          label: const Text('Save waymark'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
