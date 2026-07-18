part of '../shell_screens.dart';

class EntryPreview extends StatelessWidget {
  const EntryPreview({
    super.key,
    required this.title,
    required this.excerpt,
    required this.mood,
    required this.date,
    this.occurredAt,
    this.entryId,
    this.isImportant = false,
    this.importantReason,
    this.selectedOptions = const [],
    this.sliderValues = const [],
    this.moodLogs = const [],
    this.promptAnswers = const [],
    this.photos = const [],
    this.photoPathResolver,
    this.weatherTempC,
    this.weatherCondition,
    this.health,
    this.moodIconSet = 'facial',
    this.onEdit,
    this.onDelete,
  });

  final String title;
  final String excerpt;
  final int mood;
  final String date;
  final DateTime? occurredAt;
  final String? entryId;
  final bool isImportant;
  final String? importantReason;
  final List<GroupOption> selectedOptions;
  final List<SliderValue> sliderValues;
  final List<MoodLog> moodLogs;
  final List<PromptAnswer> promptAnswers;
  final List<EntryPhoto> photos;
  final Future<String> Function(String relativePath)? photoPathResolver;
  final double? weatherTempC;
  final String? weatherCondition;
  final HealthSummary? health;
  final String moodIconSet;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  Future<void> _showActions(BuildContext context, VoidCallback? editEntry) =>
      showModalBottomSheet<void>(
        context: context,
        builder: (sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (editEntry != null)
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Edit'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    editEntry();
                  },
                ),
              if (onDelete != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Delete'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    onDelete!();
                  },
                ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsViewModel?>();
    final resolvedMoodIconSet = settings?.pref('mood_icon_set') ?? moodIconSet;
    final moodGraphEnabled =
        settings?.pref('entry_mood_graph_enabled') != 'false';
    final safeMood = mood.clamp(1, 5).toInt();
    final moodColor = context.waymarkColors.moods[safeMood - 1];
    final scheme = Theme.of(context).colorScheme;
    final time = occurredAt == null
        ? null
        : TimeOfDay.fromDateTime(occurredAt!).format(context);
    final weather = [
      if (weatherTempC != null) '${weatherTempC!.round()}°C',
      if (weatherCondition?.isNotEmpty ?? false) weatherCondition!,
    ].join(' · ');
    final hasHealth =
        health?.steps != null ||
        health?.activeCalories != null ||
        health?.distanceMeters != null ||
        (health?.workouts ?? 0) > 0;
    final reason = importantReason?.trim();
    final importanceLabel = (reason?.isNotEmpty ?? false)
        ? reason
        : isImportant
        ? 'Important'
        : null;
    final dependencies = context.read<AppDependencies?>();
    final editEntry =
        onEdit ??
        (dependencies == null || entryId == null
            ? null
            : () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ChangeNotifierProvider(
                    create: (_) =>
                        EditorViewModel(dependencies, entryId: entryId)..load(),
                    child: const EntryEditorScreen(),
                  ),
                ),
              ));
    return GestureDetector(
      onLongPress: editEntry != null || onDelete != null
          ? () => _showActions(context, editEntry)
          : null,
      child: WaymarkCard(
        padding: const EdgeInsets.all(16),
        color: Color.alphaBlend(
          moodColor.withValues(alpha: 0.12),
          scheme.surfaceContainerLow,
        ),
        semanticLabel: '$title, mood $safeMood of 5, $date',
        onTap: editEntry,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        time == null ? date : '$date · $time',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      if (weather.isNotEmpty)
                        _EntryMetaPill(
                          icon: Icons.cloud_outlined,
                          label: weather,
                          color: scheme.primary,
                        ),
                      if (importanceLabel != null)
                        _EntryMetaPill(
                          icon: Icons.star,
                          label: importanceLabel,
                          color: context.waymarkColors.warning,
                        ),
                    ],
                  ),
                ),
                if (editEntry != null) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (excerpt.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              _ExpandableJournalText(excerpt),
            ],
            const SizedBox(height: 14),
            Text(
              'Mood entries',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: 5),
            if (moodGraphEnabled && moodLogs.length > 1) ...[
              _EntryMoodGraph(logs: moodLogs),
              const SizedBox(height: 8),
            ],
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (moodLogs.isEmpty)
                  _MoodTimelineItem(
                    score: safeMood,
                    loggedAt: occurredAt,
                    iconSet: resolvedMoodIconSet,
                  ),
                for (final log in moodLogs.reversed)
                  _MoodTimelineItem(
                    score: log.moodScore,
                    loggedAt: log.loggedAt,
                    iconSet: resolvedMoodIconSet,
                  ),
              ],
            ),
            if (hasHealth) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (health?.steps case final steps?)
                    _EntryHealthItem(
                      icon: Icons.directions_walk,
                      label: '$steps steps',
                      color: scheme.secondary,
                    ),
                  if (health?.activeCalories case final calories?)
                    _EntryHealthItem(
                      icon: Icons.local_fire_department_outlined,
                      label: '${calories.round()} kcal',
                      color: scheme.secondary,
                    ),
                  if (health?.distanceMeters case final meters?)
                    _EntryHealthItem(
                      icon: Icons.route_outlined,
                      label: '${(meters / 1000).toStringAsFixed(1)} km',
                      color: scheme.secondary,
                    ),
                  if ((health?.workouts ?? 0) > 0)
                    _EntryHealthItem(
                      icon: Icons.fitness_center,
                      label:
                          '${health!.workouts} workout${health!.workouts == 1 ? '' : 's'}',
                      color: scheme.secondary,
                    ),
                ],
              ),
            ],
            if (sliderValues.isNotEmpty) ...[
              const SizedBox(height: 14),
              for (final value in sliderValues) ...[
                _EntrySliderBar(value),
                if (value != sliderValues.last) const SizedBox(height: 10),
              ],
            ],
            if (selectedOptions.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final option in selectedOptions)
                    _EntryActivityChip(
                      option: option,
                      fallbackColor: moodColor,
                    ),
                ],
              ),
            ],
            if (promptAnswers.isNotEmpty) ...[
              const SizedBox(height: 14),
              for (final answer in promptAnswers) ...[
                Builder(
                  builder: (context) {
                    final color = waymarkColor(answer.color, moodColor);
                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.08),
                        border: Border.all(
                          color: color.withValues(alpha: 0.28),
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                waymarkIcon(answer.icon),
                                size: 15,
                                color: color,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  answer.question,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.labelMedium,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(answer.answer),
                        ],
                      ),
                    );
                  },
                ),
                if (answer != promptAnswers.last) const SizedBox(height: 10),
              ],
            ],
            if (photos.isNotEmpty) ...[
              const SizedBox(height: 14),
              _EntryPhotos(
                photos: photos,
                resolvePath: photoPathResolver ?? dependencies?.photos.filePath,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ExpandableJournalText extends StatefulWidget {
  const _ExpandableJournalText(this.text);

  final String text;

  @override
  State<_ExpandableJournalText> createState() => _ExpandableJournalTextState();
}

class _ExpandableJournalTextState extends State<_ExpandableJournalText> {
  var expanded = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style = Theme.of(context).textTheme.bodyMedium;
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: style),
        maxLines: 4,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: constraints.maxWidth);
      final canExpand = painter.didExceedMaxLines;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.text,
            maxLines: expanded ? null : 4,
            overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
          ),
          if (canExpand)
            TextButton.icon(
              onPressed: () => setState(() => expanded = !expanded),
              icon: Icon(
                expanded ? Icons.expand_less : Icons.expand_more,
                size: 18,
              ),
              label: Text(expanded ? 'Show less' : 'Show more'),
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.only(top: 4),
              ),
            ),
        ],
      );
    },
  );
}

class _EntryActivityChip extends StatelessWidget {
  const _EntryActivityChip({required this.option, required this.fallbackColor});

  final GroupOption option;
  final Color fallbackColor;

  @override
  Widget build(BuildContext context) {
    final color = waymarkColor(option.groupColor, fallbackColor);
    return Chip(
      avatar: Icon(waymarkIcon(option.icon), size: 15, color: color),
      label: Text(option.name),
      backgroundColor: color.withValues(alpha: 0.11),
      side: BorderSide(color: color.withValues(alpha: 0.28)),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _EntryHealthItem extends StatelessWidget {
  const _EntryHealthItem({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 3),
      Text(label, style: Theme.of(context).textTheme.labelSmall),
    ],
  );
}

class _EntryMetaPill extends StatelessWidget {
  const _EntryMetaPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 220),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      border: Border.all(color: color.withValues(alpha: 0.3)),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(label, style: Theme.of(context).textTheme.labelSmall),
        ),
      ],
    ),
  );
}

class _MoodTimelineItem extends StatelessWidget {
  const _MoodTimelineItem({
    required this.score,
    required this.iconSet,
    this.loggedAt,
  });

  final int score;
  final String iconSet;
  final DateTime? loggedAt;

  @override
  Widget build(BuildContext context) {
    final safeScore = score.clamp(1, 5).toInt();
    final color = context.waymarkColors.moods[safeScore - 1];
    final foreground =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    final time = loggedAt == null
        ? null
        : TimeOfDay.fromDateTime(loggedAt!).format(context);
    final label = time == null
        ? 'Mood $safeScore of 5'
        : 'Mood $safeScore of 5 at $time';
    return Tooltip(
      message: label,
      child: Semantics(
        container: true,
        label: label,
        child: ExcludeSemantics(
          child: Container(
            padding: EdgeInsets.fromLTRB(4, 3, time == null ? 4 : 7, 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              border: Border.all(color: color.withValues(alpha: 0.35)),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    moodIcon(iconSet, safeScore),
                    size: 17,
                    color: foreground,
                  ),
                ),
                if (time != null) ...[
                  const SizedBox(width: 5),
                  Text(time, style: Theme.of(context).textTheme.labelSmall),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EntryMoodGraph extends StatelessWidget {
  const _EntryMoodGraph({required this.logs});

  final List<MoodLog> logs;

  @override
  Widget build(BuildContext context) {
    final sorted = [...logs]..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
    final description = sorted
        .map(
          (log) =>
              '${TimeOfDay.fromDateTime(log.loggedAt).format(context)}: mood ${log.moodScore} of 5',
        )
        .join('; ');
    final color = Theme.of(context).colorScheme.primary;
    return Semantics(
      image: true,
      label: 'Mood graph with ${sorted.length} entries. $description',
      child: ExcludeSemantics(
        child: SizedBox(
          height: 76,
          child: LineChart(
            LineChartData(
              minX: 0,
              maxX: (sorted.length - 1).toDouble(),
              minY: .5,
              maxY: 5.5,
              gridData: FlGridData(
                drawVerticalLine: false,
                horizontalInterval: 1,
                getDrawingHorizontalLine: (_) => FlLine(
                  color: Theme.of(context).dividerColor.withValues(alpha: .25),
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              titlesData: const FlTitlesData(
                topTitles: AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
              ),
              lineTouchData: const LineTouchData(enabled: false),
              lineBarsData: [
                LineChartBarData(
                  spots: [
                    for (var index = 0; index < sorted.length; index++)
                      FlSpot(
                        index.toDouble(),
                        sorted[index].moodScore.toDouble(),
                      ),
                  ],
                  color: color,
                  barWidth: 3,
                  isCurved: true,
                  preventCurveOverShooting: true,
                  dotData: const FlDotData(show: true),
                  belowBarData: BarAreaData(
                    show: true,
                    color: color.withValues(alpha: .08),
                  ),
                ),
              ],
            ),
            duration: Duration.zero,
          ),
        ),
      ),
    );
  }
}

class _EntrySliderBar extends StatelessWidget {
  const _EntrySliderBar(this.slider);

  final SliderValue slider;

  @override
  Widget build(BuildContext context) {
    final range = slider.sliderMax - slider.sliderMin;
    final progress = range <= 0
        ? 1.0
        : ((slider.value - slider.sliderMin) / range)
              .clamp(0.0, 1.0)
              .toDouble();
    final labelIndex = slider.value - slider.sliderMin;
    final labels = slider.sliderLabels;
    final valueLabel =
        labels != null && labelIndex >= 0 && labelIndex < labels.length
        ? labels[labelIndex]
        : '${slider.value}';
    final color = waymarkColor(
      slider.groupColor,
      Theme.of(context).colorScheme.primary,
    );
    final scaleLabel =
        '${slider.value} on a ${slider.sliderMin}–${slider.sliderMax} scale';
    final notesLabel = switch (slider.notes?.trim()) {
      final notes? when notes.isNotEmpty => ', Notes: $notes',
      _ => '',
    };
    return Semantics(
      container: true,
      label: '${slider.groupName}: $valueLabel, $scaleLabel$notesLabel',
      child: ExcludeSemantics(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.07),
            border: Border.all(color: color.withValues(alpha: 0.22)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      waymarkIcon(slider.groupIcon),
                      size: 17,
                      color: color,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      slider.groupName,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        valueLabel,
                        textAlign: TextAlign.end,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: color,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(99),
              ),
              if (slider.notes case final notes? when notes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    notes,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EntryPhotos extends StatelessWidget {
  const _EntryPhotos({required this.photos, this.resolvePath});

  final List<EntryPhoto> photos;
  final Future<String> Function(String relativePath)? resolvePath;

  Future<void> _showPhoto(
    BuildContext context,
    String filePath,
    String label,
  ) => showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 720,
        height: MediaQuery.sizeOf(dialogContext).height * 0.72,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: Colors.black,
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4,
                child: Image.file(
                  File(filePath),
                  width: double.infinity,
                  height: double.infinity,
                  fit: BoxFit.contain,
                  semanticLabel: label,
                  errorBuilder: (_, _, _) => const ColoredBox(
                    color: Colors.black,
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white70,
                      size: 48,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton.filledTonal(
                tooltip: 'Close photo',
                onPressed: () => Navigator.pop(dialogContext),
                icon: const Icon(Icons.close),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final photo in photos)
        if (resolvePath == null)
          Chip(
            avatar: const Icon(Icons.photo_outlined, size: 15),
            label: Text(photo.relativePath),
            visualDensity: VisualDensity.compact,
          )
        else
          FutureBuilder<String>(
            future: resolvePath!(photo.relativePath),
            builder: (context, snapshot) {
              final thumbnail = ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox.square(
                  dimension: 72,
                  child: snapshot.hasData
                      ? Image.file(
                          File(snapshot.data!),
                          cacheWidth:
                              (72 * MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                          cacheHeight:
                              (72 * MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const ColoredBox(
                            color: Colors.black12,
                            child: Icon(Icons.broken_image_outlined),
                          ),
                        )
                      : ColoredBox(
                          color: Colors.black12,
                          child: Icon(
                            snapshot.hasError
                                ? Icons.broken_image_outlined
                                : Icons.photo_outlined,
                          ),
                        ),
                ),
              );
              if (!snapshot.hasData) return thumbnail;
              final label = 'View photo ${photo.relativePath}';
              return Semantics(
                button: true,
                label: label,
                child: Tooltip(
                  message: label,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () =>
                        _showPhoto(context, snapshot.data!, photo.relativePath),
                    child: thumbnail,
                  ),
                ),
              );
            },
          ),
    ],
  );
}

class GoalPreview extends StatelessWidget {
  const GoalPreview({
    super.key,
    required this.title,
    required this.progress,
    required this.detail,
    required this.streak,
    required this.icon,
    this.onEdit,
    this.onToggle,
    this.onDelete,
  });

  final String title;
  final double progress;
  final String detail;
  final String streak;
  final IconData icon;
  final VoidCallback? onEdit;
  final VoidCallback? onToggle;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => WaymarkCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(child: Icon(icon)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            if (onEdit != null)
              IconButton(
                onPressed: onEdit,
                tooltip: 'Edit $title',
                icon: const Icon(Icons.edit_outlined),
              ),
            if (onDelete != null)
              IconButton(
                onPressed: onDelete,
                tooltip: 'Delete $title',
                icon: const Icon(Icons.delete_outline),
              ),
            if (onToggle != null)
              IconButton(
                onPressed: onToggle,
                tooltip: 'Mark $title done',
                icon: const Icon(Icons.check_circle_outline),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Semantics(
          label: '$detail complete',
          value: '${(progress * 100).round()} percent',
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 10,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(detail, style: const TextStyle(fontWeight: FontWeight.w700)),
            Flexible(
              child: Text(
                streak,
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface.withValues(alpha: .7),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16),
        const SizedBox(width: 5),
        Flexible(child: Text(text)),
      ],
    ),
  );
}
