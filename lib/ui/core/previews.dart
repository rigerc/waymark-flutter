import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';

import '../../domain/models/models.dart';
import '../features/shell_screens.dart';
import 'waymark_theme.dart';
import 'widgets.dart';

@Preview(
  name: 'Mood picker · light',
  size: Size(390, 160),
  brightness: Brightness.light,
)
Widget moodPickerLightPreview() =>
    _frame(MoodPicker(value: 4, onChanged: (_) {}), Brightness.light);

@Preview(
  name: 'Mood picker · dark',
  size: Size(390, 160),
  brightness: Brightness.dark,
)
Widget moodPickerDarkPreview() => _frame(
  MoodPicker(value: 2, iconSet: 'weather', onChanged: (_) {}),
  Brightness.dark,
);

@Preview(
  name: 'Mood picker · abstract',
  size: Size(390, 160),
  brightness: Brightness.light,
)
Widget moodPickerAbstractPreview() => _frame(
  MoodPicker(value: 3, iconSet: 'abstract', onChanged: (_) {}),
  Brightness.light,
);

@Preview(
  name: 'Entry card · light',
  size: Size(390, 850),
  brightness: Brightness.light,
)
Widget entryCardLightPreview() => _entryCardPreview(Brightness.light);

@Preview(
  name: 'Entry card · dark',
  size: Size(390, 850),
  brightness: Brightness.dark,
)
Widget entryCardDarkPreview() => _entryCardPreview(Brightness.dark);

Widget _entryCardPreview(Brightness brightness) => _frame(
  EntryPreview(
    title: 'A quiet turning point',
    excerpt:
        'I noticed the tension leave after the walk. The evening felt lighter, and I want to remember how gradually the day changed once I stepped outside.',
    mood: 4,
    date: 'Today',
    occurredAt: DateTime(2026, 7, 12, 18, 40),
    isImportant: true,
    importantReason: brightness == Brightness.light
        ? 'A day worth keeping'
        : null,
    weatherTempC: 21,
    weatherCondition: 'Clear',
    health: const HealthSummary(
      steps: 8420,
      activeCalories: 356,
      distanceMeters: 6100,
      workouts: 1,
    ),
    moodLogs: [
      MoodLog(
        id: 'morning',
        entryId: 'today',
        moodScore: 2,
        loggedAt: DateTime(2026, 7, 12, 7, 40),
      ),
      MoodLog(
        id: 'midday',
        entryId: 'today',
        moodScore: 3,
        loggedAt: DateTime(2026, 7, 12, 12, 15),
      ),
      MoodLog(
        id: 'afternoon',
        entryId: 'today',
        moodScore: 4,
        loggedAt: DateTime(2026, 7, 12, 16, 5),
      ),
      MoodLog(
        id: 'evening',
        entryId: 'today',
        moodScore: 5,
        loggedAt: DateTime(2026, 7, 12, 18, 40),
      ),
    ],
    selectedOptions: [
      GroupOption(
        id: 'walk',
        groupId: 'activity',
        name: 'Evening walk',
        icon: 'Footprints',
        groupColor: '#10B981',
        sortOrder: 0,
        createdAt: DateTime(2026),
      ),
    ],
    sliderValues: const [
      SliderValue(
        id: 'sleep',
        groupId: 'sleep',
        groupName: 'Sleep quality',
        groupColor: '#8B5CF6',
        groupIcon: 'Moon',
        value: 4,
        notes: 'Woke up rested',
        sliderMin: 1,
        sliderMax: 5,
        sliderLabels: ['Poor', 'Low', 'Okay', 'Good', 'Great'],
      ),
    ],
    promptAnswers: const [
      PromptAnswer(
        id: 'answer',
        promptId: 'prompt',
        question: 'What was worth remembering?',
        color: '#F59E0B',
        icon: 'Sparkles',
        answer: 'The evening walk.',
      ),
    ],
    photos: [
      EntryPhoto(
        id: 'photo',
        entryId: 'today',
        relativePath: 'sunset.jpg',
        sortOrder: 0,
        createdAt: DateTime(2026),
      ),
    ],
  ),
  brightness,
);

Widget _frame(Widget child, Brightness brightness) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: brightness == Brightness.light
      ? WaymarkTheme.light
      : WaymarkTheme.dark,
  home: Scaffold(
    body: SingleChildScrollView(
      child: Center(
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    ),
  ),
);
