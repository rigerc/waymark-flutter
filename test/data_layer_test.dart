import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common/sqflite_logger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:waymark/app/app_dependencies.dart';
import 'package:waymark/data/database/app_database.dart';
import 'package:waymark/data/database/date_utils.dart';
import 'package:waymark/data/repositories/analytics_repository.dart';
import 'package:waymark/data/repositories/backup_repository.dart';
import 'package:waymark/data/repositories/entry_repository.dart';
import 'package:waymark/data/repositories/goal_repository.dart';
import 'package:waymark/data/repositories/settings_repository.dart';
import 'package:waymark/data/services/archive_service.dart';
import 'package:waymark/data/services/daylio_import_service.dart';
import 'package:waymark/data/services/daylio_parser.dart';
import 'package:waymark/data/services/platform_services.dart';
import 'package:waymark/data/services/reminder_service.dart';
import 'package:waymark/domain/models/models.dart';
import 'package:waymark/ui/features/view_models.dart';

void main() {
  late String seeds;
  var id = 0;
  String createId(String prefix) => '$prefix-${id++}';

  setUpAll(() async {
    sqfliteFfiInit();
    seeds = await File('assets/data/default_groups.json').readAsString();
  });

  Future<AppDatabase> open() => AppDatabase.open(
    factory: databaseFactoryFfi,
    path: inMemoryDatabasePath,
    defaultGroupsJson: seeds,
  );

  test('schema seeds defaults and enforces constraints', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final settings = SettingsRepository(appDb, createId: createId);

    expect((await settings.groups()).length, 16);
    expect((await settings.prompts()).single.id, 'prompt-default-worth-doing');
    await expectLater(
      EntryRepository(appDb, createId: createId).save(
        const EntryInput(
          dateKey: '2026-01-02',
          selectedOptionIds: ['missing-option'],
        ),
      ),
      throwsA(isA<DatabaseException>()),
    );
    expect(await EntryRepository(appDb).list(), isEmpty);

    await expectLater(
      appDb.database.insert('mood_entries', {
        'id': 'bad',
        'mood_score': 8,
        'content': '',
        'date_key': '2026-01-01',
        'occurred_at': '2026-01-01T12:00:00Z',
        'created_at': '2026-01-01T12:00:00Z',
        'updated_at': '2026-01-01T12:00:00Z',
      }),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('database migration adds stored health snapshot columns', () async {
    final directory = await Directory.systemTemp.createTemp(
      'waymark-health-migration',
    );
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/waymark.db';
    final legacy = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE mood_entries (id TEXT PRIMARY KEY)');
          await db.execute(
            'CREATE TABLE achievements (id TEXT PRIMARY KEY, name TEXT)',
          );
        },
      ),
    );
    await legacy.close();

    final upgraded = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(upgraded.close);
    final columns = (await upgraded.database.rawQuery(
      'PRAGMA table_info(mood_entries)',
    )).map((row) => row['name']).toSet();

    expect(
      columns,
      containsAll([
        'health_steps',
        'health_active_calories',
        'health_distance_meters',
        'health_workouts',
      ]),
    );
    expect(await upgraded.database.getVersion(), 2);
    expect(
      await upgraded.database.query(
        'sqlite_master',
        where: 'type = ? AND name = ?',
        whereArgs: ['table', 'achievements'],
      ),
      isEmpty,
    );
  });

  test('entries merge daily saves, page, search, and soft delete', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final entries = EntryRepository(appDb, createId: createId);

    final first = await entries.save(
      const EntryInput(
        dateKey: '2026-01-15',
        title: 'Full waymark',
        moodScore: 3,
        content: 'Morning note',
        isImportant: true,
        importantReason: 'Worth keeping',
        selectedOptionIds: ['opt-grp-emotions-happy'],
        sliderValues: {'grp-sleep-quality': 4},
        sliderNotes: {'grp-sleep-quality': 'Rested'},
        promptAnswers: {'prompt-default-worth-doing': 'Taking a quiet walk'},
        photoRelativePaths: ['photo.jpg'],
        weatherTempC: 12.5,
        weatherCode: 2,
        weatherCondition: 'Mainly clear',
        health: HealthSummary(
          steps: 4200,
          activeCalories: 275,
          distanceMeters: 3100,
          workouts: 1,
        ),
      ),
    );
    final merged = await entries.save(
      const EntryInput(
        dateKey: '2026-01-15',
        moodScore: 4,
        content: 'Evening note',
        isImportant: true,
      ),
    );
    expect(merged!.id, first!.id);
    expect(merged.title, 'Full waymark');
    expect(merged.isImportant, isTrue);
    expect(merged.importantReason, 'Worth keeping');
    expect(merged.content, contains('Morning note'));
    expect(merged.content, contains('Evening note'));
    expect(merged.selectedOptions.single.name, 'happy');
    expect(merged.selectedOptions.single.groupColor, '#ec4899');
    expect(merged.sliderValues.single.value, 4);
    expect(merged.sliderValues.single.notes, 'Rested');
    expect(merged.sliderValues.single.sliderLabels![3], 'Good');
    expect(merged.promptAnswers.single.answer, 'Taking a quiet walk');
    expect(merged.photos.single.relativePath, 'photo.jpg');
    expect(merged.weatherTempC, 12.5);
    expect(merged.weatherCode, 2);
    expect(merged.weatherCondition, 'Mainly clear');
    expect(merged.health?.steps, 4200);
    expect(merged.health?.activeCalories, 275);
    expect(merged.health?.distanceMeters, 3100);
    expect(merged.health?.workouts, 1);
    expect((await entries.moodLogs(first.id)).length, 2);
    await entries.addMood('2026-01-15', 2);
    await entries.addMood('2026-01-15', 5);
    await entries.save(const EntryInput(dateKey: '2026-01-15'));
    final afterMoodLogs = (await entries.get(first.id))!;
    expect(afterMoodLogs.title, 'Full waymark');
    expect(afterMoodLogs.content, contains('Morning note'));
    expect(afterMoodLogs.importantReason, 'Worth keeping');
    expect(afterMoodLogs.selectedOptions.single.name, 'happy');
    expect(afterMoodLogs.sliderValues.single.notes, 'Rested');
    expect(afterMoodLogs.promptAnswers.single.answer, 'Taking a quiet walk');
    expect(afterMoodLogs.photos.single.relativePath, 'photo.jpg');
    expect(afterMoodLogs.weatherCondition, 'Mainly clear');
    expect(afterMoodLogs.health?.steps, 4200);
    expect(afterMoodLogs.moodScore, 5);
    expect((await entries.moodLogs(first.id)).length, 4);
    for (final table in [
      'entry_selections',
      'entry_slider_values',
      'entry_prompt_answers',
      'entry_photos',
    ]) {
      expect(
        Sqflite.firstIntValue(
          await appDb.database.rawQuery(
            'SELECT COUNT(*) FROM $table WHERE entry_id = ?',
            [first.id],
          ),
        ),
        1,
      );
    }
    final listed = (await entries.list(query: 'evening')).single;
    expect(listed.isImportant, isTrue);
    expect(listed.selectedOptions.single.name, 'happy');
    expect(listed.sliderValues.single.value, 4);
    expect(listed.sliderValues.single.notes, 'Rested');
    expect(listed.moodLogs, hasLength(4));
    expect(listed.promptAnswers.single.answer, 'Taking a quiet walk');
    expect(listed.photos.single.relativePath, 'photo.jpg');
    expect((await entries.list(limit: 1)).length, 1);

    await entries.softDelete(first.id);
    expect(await entries.get(first.id), isNull);
    final replacement = await entries.save(
      const EntryInput(dateKey: '2026-01-15', moodScore: 2),
    );
    expect(replacement!.id, isNot(first.id));
    await appDb.database.delete(
      'mood_entries',
      where: 'id = ?',
      whereArgs: [replacement.id],
    );
    expect(
      Sqflite.firstIntValue(
        await appDb.database.rawQuery(
          'SELECT COUNT(*) FROM entry_mood_logs WHERE entry_id = ?',
          [replacement.id],
        ),
      ),
      0,
    );
  });

  test('explicit entry edits can clear optional fields', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final entries = EntryRepository(appDb, createId: createId);
    final saved = await entries.save(
      const EntryInput(
        dateKey: '2026-01-15',
        title: 'Temporary title',
        content: 'Keep this note',
        isImportant: true,
        importantReason: 'A turning point',
      ),
    );

    final edited = await entries.save(
      const EntryInput(dateKey: '2026-01-15', content: 'Keep this note'),
      id: saved!.id,
    );

    expect(saved.importantReason, 'A turning point');
    expect(edited!.title, isNull);
    expect(edited.isImportant, isFalse);
    expect(edited.importantReason, isNull);
  });

  test(
    'concurrent daily saves serialize without losing either update',
    () async {
      final appDb = await open();
      addTearDown(appDb.close);
      final firstRepository = EntryRepository(appDb, createId: createId);
      final secondRepository = EntryRepository(appDb, createId: createId);

      final results = await Future.wait([
        firstRepository.save(
          const EntryInput(dateKey: '2026-01-15', content: 'First update'),
        ),
        secondRepository.save(
          const EntryInput(dateKey: '2026-01-15', content: 'Second update'),
        ),
      ]);

      expect(results[0]!.id, results[1]!.id);
      final entries = await firstRepository.list();
      expect(entries, hasLength(1));
      expect(entries.single.content, contains('First update'));
      expect(entries.single.content, contains('Second update'));
    },
  );

  test('settings, prompts, preferences, and cascades work', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final settings = SettingsRepository(appDb, createId: createId);
    final emotions = (await settings.groups()).first;

    final option = await settings.addOption(emotions.id, 'Focused');
    expect(option.name, 'Focused');
    await settings.updateGroup(emotions.id, color: '#3B82F6', icon: 'Brain');
    await settings.updateOption(option.id, name: option.name, icon: 'Target');
    final styled = (await settings.groups()).first;
    expect(styled.color, '#3B82F6');
    expect(styled.icon, 'Brain');
    expect(styled.options.last.icon, 'Target');
    final slider = await settings.addSlider(
      name: 'Focus',
      min: 1,
      max: 5,
      labels: const ['None', 'Low', 'Medium', 'High', 'Deep'],
      color: '#14B8A6',
      icon: 'Hiking',
    );
    expect(slider.color, '#14B8A6');
    expect(slider.icon, 'Hiking');
    await EntryRepository(
      appDb,
      createId: createId,
    ).save(EntryInput(dateKey: '2026-01-16', sliderValues: {slider.id: 5}));
    await settings.updateGroup(
      slider.id,
      name: 'Concentration',
      sliderMin: 1,
      sliderMax: 3,
      sliderLabels: const ['Low', 'Medium', 'High'],
      color: '#3B82F6',
      icon: 'Pets',
    );
    final updatedSlider = (await settings.groups()).firstWhere(
      (group) => group.id == slider.id,
    );
    expect(updatedSlider.name, 'Concentration');
    expect(updatedSlider.sliderLabels, ['Low', 'Medium', 'High']);
    expect(updatedSlider.color, '#3B82F6');
    expect(updatedSlider.icon, 'Pets');
    final defaultSlider = await settings.addSlider(
      name: 'Default icon',
      min: 1,
      max: 2,
    );
    expect(defaultSlider.icon, 'Target');
    expect(
      (await EntryRepository(
        appDb,
      ).getByDate('2026-01-16'))!.sliderValues.single.value,
      3,
    );
    await expectLater(
      settings.addOption(emotions.id, 'focused'),
      throwsA(isA<DatabaseException>()),
    );
    final prompt = await settings.addPrompt('What helped?');
    expect((await settings.prompts()).last.id, prompt.id);
    await settings.setPreference('theme', 'light');
    expect(await settings.preference('theme'), 'light');
    await settings.deletePrompt(prompt.id);
    expect(
      (await settings.prompts()).any((item) => item.id == prompt.id),
      isFalse,
    );
  });

  test('goal streaks and linked activities use effective dates', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final goals = GoalRepository(appDb, createId: createId);
    final settings = SettingsRepository(appDb, createId: createId);
    final entries = EntryRepository(appDb, createId: createId);

    final goalId = await goals.save(title: 'Walk', frequencyPerWeek: 3);
    for (final date in ['2026-01-13', '2026-01-14', '2026-01-15']) {
      await goals.toggle(goalId, date: date);
    }
    final goal = (await goals.list(today: '2026-01-15')).single;
    expect(goal.streak, 3);
    expect(goal.completionsThisWeek, 3);

    final walking = (await settings.groups())
        .expand((group) => group.options)
        .firstWhere((option) => option.name == 'Walking');
    final linkedId = await goals.save(
      title: 'Move',
      frequencyPerWeek: 2,
      activityOptionIds: [walking.id],
    );
    await entries.save(
      EntryInput(dateKey: '2026-01-15', selectedOptionIds: [walking.id]),
    );
    expect(await goals.effectiveDates(linkedId), ['2026-01-15']);
  });

  test('analytics match synthetic cases', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final entries = EntryRepository(appDb, createId: createId);
    final analytics = AnalyticsRepository(appDb);
    await entries.save(
      const EntryInput(dateKey: '2026-01-01', moodScore: 1, content: 'Old'),
    );
    await entries.save(
      const EntryInput(
        dateKey: '2026-01-13',
        moodScore: 2,
        content: 'A hard day',
      ),
    );
    await entries.save(
      const EntryInput(dateKey: '2026-01-14', moodScore: 4, content: 'Better'),
    );
    await entries.save(
      const EntryInput(
        dateKey: '2026-01-15',
        moodScore: 5,
        content: 'Bright and calm',
        isImportant: true,
      ),
    );
    await entries.addMood('2026-01-15', 4);
    await entries.addMood('2026-01-15', 5);

    final overview = await analytics.overview(today: '2026-01-15');
    expect(overview.totalEntries, 4);
    expect(overview.averageMood, 3);
    expect(overview.currentStreak, 3);
    final recentSummary = await analytics.summary(days: 7, today: '2026-01-15');
    expect(recentSummary.totalEntries, 3);
    expect(recentSummary.averageMood, closeTo(11 / 3, 0.001));
    expect(recentSummary.bestMood, 5);
    expect((await analytics.moodDistribution(today: '2026-01-15'))[5], 1);
    expect(
      (await analytics.moodTrend(days: 3, today: '2026-01-15')).last.checkIns,
      3,
    );
  });

  test('insights build trends, associations, digest, and calendar', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final entries = EntryRepository(appDb, createId: createId);
    final analytics = AnalyticsRepository(appDb);
    for (final record in <(String, int)>[
      ('2026-01-06', 3),
      ('2026-01-07', 2),
      ('2026-01-08', 2),
      ('2026-01-13', 3),
      ('2026-01-14', 4),
      ('2026-01-15', 5),
    ]) {
      await entries.save(
        EntryInput(
          dateKey: record.$1,
          moodScore: record.$2,
          selectedOptionIds: const ['opt-grp-emotions-happy'],
        ),
      );
    }

    final trend = await analytics.moodTrend(days: 7, today: '2026-01-15');
    expect(trend, hasLength(7));
    expect(trend.where((point) => point.mood == null), hasLength(4));
    expect(movingAverage(trend).last, 4);
    await entries.save(
      const EntryInput(
        dateKey: '2026-02-01',
        moodScore: 5,
        selectedOptionIds: ['opt-grp-emotions-happy'],
      ),
    );

    final association = (await analytics.activityAssociations(
      today: '2026-01-15',
    )).single;
    expect(association.name, 'happy');
    expect(association.count, 6);
    expect(association.confidence, 'some signal');

    final digest = await analytics.weeklyDigest(today: '2026-01-15');
    expect(digest.bestDay?.date, '2026-01-15');
    expect(digest.hardestDay?.date, '2026-01-13');
    expect(digest.trendComparison, 'a bit higher than last week');
    expect(digest.emergingPattern?.name, 'happy');
    await entries.save(const EntryInput(dateKey: '2025-12-31', moodScore: 4));
    final calendar = await analytics.calendarMonth(today: '2026-01-15');
    expect(calendar, hasLength(7));
    expect(calendar.map((day) => day.date), contains('2025-12-31'));

    final monthly = await analytics.monthlySummaries(
      days: 30,
      today: '2026-01-15',
    );
    expect(monthly.map((summary) => summary.month), ['2026-01', '2025-12']);
    expect(monthly.first.entryCount, 6);
    expect(monthly.first.averageMood, closeTo(19 / 6, .001));
    expect(monthly.last.entryCount, 1);
    expect(monthly.last.averageMood, 4);

    await entries.save(const EntryInput(dateKey: '2026-01-11', moodScore: 1));
    final shiftedAssociation = (await analytics.factorInsights(
      today: '2026-01-15',
    )).single;
    expect(shiftedAssociation.delta, closeTo(1 / 6, .001));
  });

  test('insights avoid redundant analytics queries', () async {
    var queryCount = 0;
    // ignore: experimental_member_use
    final factory = SqfliteDatabaseFactoryLogger(
      databaseFactoryFfi,
      options: SqfliteLoggerOptions(
        log: (event) {
          if (event is SqfliteLoggerSqlEvent &&
              event.type == SqliteSqlCommandType.query) {
            queryCount++;
          }
        },
      ),
    );
    final appDb = await AppDatabase.open(
      factory: factory,
      path: inMemoryDatabasePath,
      defaultGroupsJson: seeds,
    );
    addTearDown(appDb.close);
    final dependencies = AppDependencies.forDatabase(appDb);
    await dependencies.entries.save(
      const EntryInput(
        dateKey: '2026-01-15',
        moodScore: 4,
        selectedOptionIds: ['opt-grp-emotions-happy'],
      ),
    );
    queryCount = 0;
    final insights = InsightsViewModel(
      dependencies,
      now: DateTime(2026, 1, 15),
    );
    addTearDown(insights.dispose);

    await insights.load();

    expect(queryCount, lessThanOrEqualTo(14));
    expect(insights.overview.totalEntries, 1);
    expect(insights.factors, isEmpty);
  });

  test(
    'core view models persist entry, journal, mood, and goal flows',
    () async {
      final appDb = await open();
      addTearDown(appDb.close);
      final dependencies = AppDependencies.forDatabase(appDb);
      final today = TodayViewModel(dependencies);
      final editor = EditorViewModel(dependencies);
      final journal = JournalViewModel(
        dependencies,
        now: DateTime(2026, 1, 15),
      );
      final goals = GoalsViewModel(dependencies);

      await today.logMood(4);
      await editor.save(
        const EntryInput(
          dateKey: '2026-01-15',
          title: 'Saved from editor',
          content: 'A searchable reflection',
        ),
      );
      journal.query = 'searchable';
      await journal.load();
      await goals.save(title: 'Walk outside', frequency: 3);
      await goals.toggle(goals.goals.single.id);

      expect(today.todayEntry?.moodScore, 4);
      expect(journal.entries.single.title, 'Saved from editor');
      expect(goals.goals.single.alreadyCompletedToday, isTrue);
      journal.dispose();
      editor.dispose();
    },
  );

  test('today loads the entire current month only', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final dependencies = AppDependencies.forDatabase(appDb);
    final now = DateTime.now();
    await dependencies.entries.save(
      EntryInput(
        dateKey: dateKey(DateTime(now.year, now.month - 1, 15)),
        title: 'Previous month',
      ),
    );
    await dependencies.entries.save(
      EntryInput(
        dateKey: dateKey(DateTime(now.year, now.month, 15)),
        title: 'Current month',
      ),
    );
    await dependencies.entries.save(
      EntryInput(
        dateKey: dateKey(DateTime(now.year, now.month + 1, 15)),
        title: 'Next month',
      ),
    );
    final today = TodayViewModel(dependencies);
    addTearDown(today.dispose);

    await today.load();

    expect(today.recent.map((entry) => entry.title), ['Current month']);
  });

  test('editor enriches today mood row without losing mood history', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final dependencies = AppDependencies.forDatabase(appDb);
    final moodOnly = await dependencies.entries.addMood(todayKey(), 4);
    final editor = EditorViewModel(dependencies);
    addTearDown(editor.dispose);

    await editor.load();
    expect(editor.entry?.id, moodOnly?.id);
    expect(editor.entry?.moodScore, 4);
    final saved = await editor.save(
      EntryInput(
        dateKey: todayKey(),
        title: 'Today',
        moodScore: editor.entry?.moodScore,
        content: 'A full reflection',
        isImportant: true,
        importantReason: 'Worth remembering',
        selectedOptionIds: const ['opt-grp-emotions-happy'],
        sliderValues: const {'grp-sleep-quality': 4},
        sliderNotes: const {'grp-sleep-quality': 'Rested'},
        promptAnswers: const {'prompt-default-worth-doing': 'Taking a walk'},
        photoRelativePaths: const ['photo.jpg'],
        weatherTempC: 12.5,
        weatherCode: 2,
        weatherCondition: 'Mainly clear',
      ),
    );

    expect(saved?.id, moodOnly?.id);
    expect(saved?.title, 'Today');
    expect(saved?.moodScore, 4);
    expect(saved?.selectedOptions.single.name, 'happy');
    expect(saved?.sliderValues.single.notes, 'Rested');
    expect(saved?.promptAnswers.single.answer, 'Taking a walk');
    expect(saved?.photos.single.relativePath, 'photo.jpg');
    expect(await dependencies.entries.moodLogs(saved!.id), hasLength(1));
  });

  test('editor keeps photo files aligned with persisted rows', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final photos = _FakePhotoService();
    final dependencies = AppDependencies.forDatabase(appDb, photos: photos);
    final saved = await dependencies.entries.save(
      const EntryInput(
        dateKey: '2026-01-15',
        photoRelativePaths: ['existing.jpg'],
      ),
    );
    final editor = EditorViewModel(dependencies, entryId: saved!.id);
    addTearDown(editor.dispose);
    await editor.load();

    await editor.removePhoto('existing.jpg');
    expect(photos.deleted, isEmpty);
    await editor.save(
      const EntryInput(dateKey: '2026-01-15', photoRelativePaths: []),
    );
    expect(photos.deleted, ['existing.jpg']);
    expect((await dependencies.entries.get(saved.id))?.photos, isEmpty);

    photos.nextPick = ['discarded.jpg'];
    await editor.attachPhoto();
    await editor.discardUnsavedPhotos();
    expect(photos.deleted, ['existing.jpg', 'discarded.jpg']);

    photos.nextPick = ['saved.jpg'];
    await editor.attachPhoto();
    await editor.save(
      const EntryInput(
        dateKey: '2026-01-15',
        photoRelativePaths: ['saved.jpg'],
      ),
    );
    expect(photos.deleted, isNot(contains('saved.jpg')));
    expect(
      (await dependencies.entries.get(saved.id))?.photos.single.relativePath,
      'saved.jpg',
    );
  });

  test('entry pages hydrate related rows for every entry', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final entries = EntryRepository(appDb, createId: createId);
    for (final date in ['2026-01-14', '2026-01-15']) {
      await entries.save(
        EntryInput(
          dateKey: date,
          moodScore: 4,
          selectedOptionIds: const ['opt-grp-emotions-happy'],
          sliderValues: const {'grp-sleep-quality': 4},
          promptAnswers: const {'prompt-default-worth-doing': 'A useful test'},
          photoRelativePaths: ['$date.jpg'],
        ),
      );
    }

    final page = await entries.list(limit: 2);

    expect(page, hasLength(2));
    for (final entry in page) {
      expect(entry.selectedOptions.single.name, 'happy');
      expect(entry.sliderValues.single.value, 4);
      expect(entry.moodLogs.single.moodScore, 4);
      expect(entry.promptAnswers.single.answer, 'A useful test');
      expect(entry.photos.single.relativePath, '${entry.dateKey}.jpg');
    }
  });

  test('legacy burner preference does not block editor saves', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final dependencies = AppDependencies.forDatabase(appDb);
    await dependencies.settings.setPreference('burner_mode', 'true');
    final editor = EditorViewModel(dependencies);
    addTearDown(editor.dispose);

    await editor.load();
    final saved = await editor.save(
      const EntryInput(dateKey: '2026-01-15', content: 'Still persists'),
    );

    expect(saved?.content, 'Still persists');
    expect((await dependencies.entries.list()).single.id, saved?.id);
  });

  test('context APIs run only while adding or editing entries', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final weather = _CountingWeatherService();
    final health = _CountingHealthService();
    final dependencies = AppDependencies.forDatabase(
      appDb,
      weather: weather,
      health: health,
    );
    final settings = SettingsViewModel(dependencies);
    final today = TodayViewModel(dependencies);
    final journal = JournalViewModel(dependencies);
    addTearDown(settings.dispose);
    addTearDown(today.dispose);
    addTearDown(journal.dispose);

    await settings.toggleWeather(true);
    await settings.toggleHealth(true);
    await today.load();
    await journal.load();

    expect(health.authorizationCalls, 1);
    expect(health.dayCalls, 0);
    expect(weather.currentCalls, 0);

    await today.logMood(4);
    final stored = (await dependencies.entries.list()).single;

    expect(health.dayCalls, 1);
    expect(weather.currentCalls, 1);
    expect(stored.health?.steps, 8420);
    expect(stored.weatherCondition, 'Clear');
    expect(today.moodLogMessage, 'Mood saved.');
    expect(await dependencies.entries.moodLogs(stored.id), hasLength(1));

    final editor = EditorViewModel(dependencies, entryId: stored.id);
    addTearDown(editor.dispose);
    await editor.load();
    expect(health.dayCalls, 2);
    expect(weather.currentCalls, 2);

    await today.load();
    await journal.load();
    expect(health.dayCalls, 2);
    expect(weather.currentCalls, 2);
  });

  test('quick mood logging is duplicate-safe when context fails', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final dependencies = AppDependencies.forDatabase(
      appDb,
      weather: _NeverWeatherService(),
      health: _FailingHealthDayService(),
    );
    await dependencies.settings.setPreference('weather_enabled', 'true');
    await dependencies.settings.setPreference('health_enabled', 'true');
    final today = TodayViewModel(
      dependencies,
      contextTimeout: const Duration(milliseconds: 20),
    );
    addTearDown(today.dispose);

    final first = today.logMood(4);
    expect(today.loggingMood, isTrue);
    expect(await today.logMood(4), isFalse);
    expect(await first, isTrue);

    final entry = (await dependencies.entries.list()).single;
    expect(entry.moodScore, 4);
    expect(await dependencies.entries.moodLogs(entry.id), hasLength(1));
    expect(today.loggingMood, isFalse);
    expect(today.moodLogMessage, 'Mood saved without optional context.');
  });

  test('context failures are clear and do not alter entries', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final entries = EntryRepository(appDb, createId: createId);
    final original = await entries.save(
      EntryInput(dateKey: todayKey(), content: 'Keep this entry'),
    );
    final unavailableDependencies = AppDependencies.forDatabase(
      appDb,
      health: _DeniedHealthService(),
      weather: _UnavailableWeatherService(),
    );
    final settings = SettingsViewModel(unavailableDependencies);
    addTearDown(settings.dispose);

    await settings.toggleHealth(true);
    expect(settings.pref('health_enabled'), 'false');
    expect(
      settings.platformMessage,
      'Health access could not be enabled. Check health permissions and try again.',
    );

    await settings.toggleWeather(true);
    final unavailableEditor = EditorViewModel(unavailableDependencies);
    addTearDown(unavailableEditor.dispose);
    await unavailableEditor.load();
    expect(
      unavailableEditor.contextMessage,
      'Location access is required to attach weather.',
    );

    final failedEditor = EditorViewModel(
      AppDependencies.forDatabase(
        appDb,
        health: _DeniedHealthService(),
        weather: _FailingWeatherService(),
      ),
    );
    addTearDown(failedEditor.dispose);
    await failedEditor.load();
    expect(failedEditor.contextMessage, 'Current weather could not be loaded.');
    expect((await entries.get(original!.id))?.content, 'Keep this entry');
  });

  test(
    'health authorizes and loads daily data without a Health Connect gate',
    () async {
      final health = _FakeHealth([
        _healthPoint(HealthDataType.STEPS, 4200, HealthDataUnit.COUNT),
        _healthPoint(
          HealthDataType.ACTIVE_ENERGY_BURNED,
          275,
          HealthDataUnit.KILOCALORIE,
        ),
        _healthPoint(
          HealthDataType.DISTANCE_WALKING_RUNNING,
          3100,
          HealthDataUnit.METER,
        ),
        _healthPoint(HealthDataType.WORKOUT, 1, HealthDataUnit.COUNT),
      ]);
      final service = HealthService(health: health);

      expect(await service.authorize(), isTrue);
      final summary = await service.day(DateTime(2026, 1, 15));

      expect(health.configureCalls, 1);
      expect(health.permissionChecks, 1);
      expect(health.authorizationCalls, 1);
      expect(
        health.checkedTypes,
        contains(HealthDataType.DISTANCE_WALKING_RUNNING),
      );
      expect(
        health.readTypes,
        contains(HealthDataType.DISTANCE_WALKING_RUNNING),
      );
      expect(summary?.steps, 4200);
      expect(summary?.activeCalories, 275);
      expect(summary?.distanceMeters, 3100);
      expect(summary?.workouts, 1);
      expect(health.readStart, DateTime(2026, 1, 15));
      expect(health.readEnd, DateTime(2026, 1, 16));
    },
  );

  test('health uses Android distance type when requesting access', () async {
    final health = _FakeHealth(
      [_healthPoint(HealthDataType.DISTANCE_DELTA, 3100, HealthDataUnit.METER)],
      distanceType: HealthDataType.DISTANCE_DELTA,
      permissionResult: false,
    );
    final service = HealthService(health: health);

    expect(await service.authorize(), isTrue);
    final summary = await service.day(DateTime(2026, 1, 15));

    expect(health.authorizationCalls, 1);
    expect(health.authorizationTypes, contains(HealthDataType.DISTANCE_DELTA));
    expect(
      health.authorizationTypes,
      isNot(contains(HealthDataType.DISTANCE_WALKING_RUNNING)),
    );
    expect(health.readTypes, contains(HealthDataType.DISTANCE_DELTA));
    expect(summary?.distanceMeters, 3100);
  });

  test('health reuses existing Android permissions', () async {
    final health = _FakeHealth(
      const [],
      distanceType: HealthDataType.DISTANCE_DELTA,
      permissionResult: true,
    );

    expect(await HealthService(health: health).authorize(), isTrue);
    expect(health.permissionChecks, 1);
    expect(health.authorizationCalls, 0);
    expect(health.checkedTypes, contains(HealthDataType.DISTANCE_DELTA));
  });

  test('health treats an empty day as unavailable data', () async {
    expect(
      await HealthService(
        health: _FakeHealth(const []),
      ).day(DateTime(2026, 1, 15)),
      isNull,
    );
  });

  test('weather loads Open-Meteo data and reports HTTP failures', () async {
    Uri? requested;
    final service = WeatherService(
      locate: () async => (latitude: 51.507351, longitude: -0.127758),
      client: MockClient((request) async {
        requested = request.url;
        return http.Response(
          '{"current":{"temperature_2m":12.5,"weather_code":2.0}}',
          200,
        );
      }),
    );

    final weather = await service.current();

    expect(requested?.queryParameters['latitude'], '51.51');
    expect(requested?.queryParameters['longitude'], '-0.13');
    expect(weather?.temperatureC, 12.5);
    expect(weather?.condition, 'Mainly clear');

    final failing = WeatherService(
      locate: () async => (latitude: 51.5, longitude: -0.1),
      client: MockClient((_) async => http.Response('Unavailable', 503)),
    );
    await expectLater(failing.current(), throwsA(isA<HttpException>()));

    final stalled = Completer<http.Response>();
    final timingOut = WeatherService(
      locate: () async => (latitude: 51.5, longitude: -0.1),
      client: MockClient((_) => stalled.future),
      requestTimeout: const Duration(milliseconds: 10),
    );
    await expectLater(timingOut.current(), throwsA(isA<TimeoutException>()));
  });

  test('release Android manifest uses coarse weather location only', () async {
    final manifest = await File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsString();
    expect(manifest, contains('android.permission.INTERNET'));
    expect(manifest, contains('android.permission.ACCESS_COARSE_LOCATION'));
    expect(
      manifest,
      isNot(contains('android.permission.ACCESS_FINE_LOCATION')),
    );
  });

  test(
    'release Android builds require production signing properties',
    () async {
      final gradle = await File('android/app/build.gradle.kts').readAsString();
      expect(gradle, contains('rootProject.file("key.properties")'));
      expect(gradle, contains('gradle.taskGraph.whenReady'));
      expect(gradle, contains('signingConfigs.findByName("release")'));
      expect(gradle, isNot(contains('gradle.startParameter.taskNames')));
      expect(gradle, isNot(contains('signingConfigs.getByName("debug")')));
    },
  );

  test('PIN retry guard applies and clears cooldown', () {
    final guard = PinRetryGuard();
    for (var attempt = 0; attempt < 5; attempt++) {
      guard.record(false);
    }
    expect(guard.locked, isTrue);
    guard.record(true);
    expect(guard.locked, isFalse);
  });

  test('daily reminders recur at local wall-clock time across DST', () async {
    tz_data.initializeTimeZones();
    final location = tz.getLocation('America/New_York');
    tz.setLocalLocation(location);
    addTearDown(() => tz.setLocalLocation(tz.UTC));
    final beforeDst = tz.TZDateTime(location, 2026, 3, 7, 21);
    final schedule = dailyReminderSchedule(
      hour: 20,
      minute: 15,
      now: beforeDst,
    );

    expect(schedule.date, tz.TZDateTime(location, 2026, 3, 8, 20, 15));
    expect(schedule.date.hour, 20);
    expect(schedule.date.timeZoneOffset, isNot(beforeDst.timeZoneOffset));
    expect(schedule.components, DateTimeComponents.time);

    final service = _RecordingReminderService();
    await service.schedule(
      hour: 20,
      minute: 15,
      title: ' Reminder ',
      body: ' Body ',
    );
    expect(service.cancelCalls, 1);
    expect(service.components, DateTimeComponents.time);
    expect(service.date?.hour, 20);
    expect(service.date?.minute, 15);
    expect(service.title, 'Reminder');
    expect(service.body, 'Body');
  });

  test('date calculations are stable across boundaries', () {
    expect(addDays('2024-02-28', 1), '2024-02-29');
    expect(addDays('2024-12-31', 1), '2025-01-01');
    expect(mondayOfWeek('2026-01-15'), '2026-01-12');
    expect(longDate(DateTime(2026, 7, 12)), 'Sunday, July 12');
    expect(
      calculateStreak([
        '2026-01-15',
        '2026-01-14',
        '2026-01-13',
      ], today: '2026-01-15'),
      3,
    );
  });

  test('backup v3 round-trips and Daylio CSV handles quotes and HTML', () async {
    final source = await open();
    final target = await open();
    addTearDown(source.close);
    addTearDown(target.close);
    final settings = SettingsRepository(source, createId: createId);
    final groups = await settings.groups();
    final option = groups
        .firstWhere((group) => group.type == GroupType.category)
        .options
        .first;
    final slider = groups.firstWhere((group) => group.type == GroupType.slider);
    final prompt = (await settings.prompts()).first;
    await settings.setPreference('health_enabled', 'true');
    await settings.setPreference('bio_name', 'Alex');
    await settings.setPreference('bio_date_of_birth', '1990-01-02');
    await settings.setPreference('bio_gender', 'Non-binary');

    final entry = await EntryRepository(source, createId: createId).save(
      EntryInput(
        dateKey: '2026-01-15',
        title: 'Complete backup',
        moodScore: 4,
        content: 'Portable entry',
        isImportant: true,
        importantReason: 'A milestone',
        weatherTempC: 12.5,
        weatherCode: 2,
        weatherCondition: 'Mainly clear',
        health: const HealthSummary(
          steps: 4200,
          activeCalories: 275,
          distanceMeters: 3100,
          workouts: 1,
        ),
        selectedOptionIds: [option.id],
        sliderValues: {slider.id: slider.sliderMax!},
        sliderNotes: {slider.id: 'Rested'},
        promptAnswers: {prompt.id: 'A walk'},
        photoRelativePaths: const ['photos/day.jpg'],
      ),
    );
    const linkedAt = '2026-01-15T08:00:00.000Z';
    await source.database.update(
      'entry_selections',
      {'created_at': linkedAt, 'source': 'import'},
      where: 'entry_id = ?',
      whereArgs: [entry!.id],
    );
    await source.database.update(
      'entry_prompt_answers',
      {'created_at': linkedAt},
      where: 'entry_id = ?',
      whereArgs: [entry.id],
    );
    await source.database.insert('tags', {
      'id': 'tag-backup',
      'name': 'Backup tag',
      'color': '#14B8A6',
      'created_at': linkedAt,
    });
    await source.database.insert('entry_tags', {
      'entry_id': entry.id,
      'tag_id': 'tag-backup',
    });

    final goals = GoalRepository(source, createId: createId);
    await goals.save(
      title: 'Linked goal',
      description: 'Uses an activity',
      frequencyPerWeek: 3,
      activityOptionIds: [option.id],
    );
    final completionGoal = await goals.save(
      title: 'Manual goal',
      frequencyPerWeek: 2,
    );
    await goals.toggle(completionGoal, date: '2026-01-15');

    const userTables = [
      'goal_activity_links',
      'goal_completions',
      'goals',
      'entry_photos',
      'entry_prompt_answers',
      'entry_slider_values',
      'entry_selections',
      'entry_mood_logs',
      'entry_tags',
      'tags',
      'mood_entries',
      'group_options',
      'groups',
      'prompts',
      'preferences',
    ];
    Future<List<String>> tableRows(AppDatabase database, String table) async {
      final rows = await database.database.query(table);
      return rows.map((row) {
        final normalized = Map<String, Object?>.from(row);
        if (table == 'preferences' &&
            (normalized['key'] as String).startsWith('bio_')) {
          normalized.remove('updated_at');
        }
        final keys = normalized.keys.toList()..sort();
        return jsonEncode({for (final key in keys) key: normalized[key]});
      }).toList()..sort();
    }

    final backup = await BackupRepository(source).export();
    expect(backup['version'], 3);
    expect(backup['bio'], {
      'name': 'Alex',
      'dateOfBirth': '1990-01-02',
      'gender': 'Non-binary',
    });
    expect(
      (backup['preferences']! as List).where(
        (row) => ((row as Map)['key'] as String).startsWith('bio_'),
      ),
      isEmpty,
    );
    final exportedEntry = (backup['entries']! as List).single as Map;
    expect(exportedEntry['is_important'], isTrue);
    expect(exportedEntry['important_reason'], 'A milestone');
    expect(exportedEntry['weather_condition'], 'Mainly clear');
    expect(exportedEntry['health_steps'], 4200);

    await target.database.transaction((txn) async {
      for (final table in userTables) {
        await txn.delete(table);
      }
    });
    await BackupRepository(target).import(backup);
    final restored = (await EntryRepository(target).list()).single;
    expect(restored.content, 'Portable entry');
    expect(restored.isImportant, isTrue);
    expect(restored.importantReason, 'A milestone');
    expect(restored.weatherCondition, 'Mainly clear');
    expect(restored.health?.steps, 4200);
    expect(restored.health?.activeCalories, 275);
    expect(restored.health?.distanceMeters, 3100);
    expect(restored.health?.workouts, 1);
    final restoredSettings = SettingsViewModel(
      AppDependencies.forDatabase(target),
    );
    await restoredSettings.load();
    expect(restoredSettings.pref('bio_name'), 'Alex');
    expect(restoredSettings.pref('bio_date_of_birth'), '1990-01-02');
    expect(restoredSettings.pref('bio_gender'), 'Non-binary');
    expect(restoredSettings.pref('health_enabled'), 'false');
    restoredSettings.dispose();
    await source.database.update(
      'preferences',
      {'value': 'false'},
      where: 'key = ?',
      whereArgs: ['health_enabled'],
    );
    for (final table in userTables) {
      expect(
        await tableRows(target, table),
        await tableRows(source, table),
        reason: '$table should survive backup restore',
      );
    }

    final fixtureTarget = await open();
    addTearDown(fixtureTarget.close);
    await fixtureTarget.reset();
    final fixture = Map<String, Object?>.from(
      jsonDecode(
            await File('test/fixtures/waymark_backup_v2.json').readAsString(),
          )
          as Map,
    );
    await BackupRepository(fixtureTarget).import(fixture);
    final fixtureEntry = (await EntryRepository(fixtureTarget).list()).single;
    expect(fixtureEntry.title, 'A clear afternoon');
    expect(fixtureEntry.weatherTempC, 12.5);

    final rows = parseDaylioCsv(
      'full_date,mood,activities,note\n2026-01-16,good,"Walk|Friends","<p>Hello, world</p>"',
    );
    expect(rows.single.mood, 4);
    expect(rows.single.activities, ['Walk', 'Friends']);
    expect(rows.single.note, 'Hello, world');
  });

  test('mature journal backup exports related rows in one pass', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final entries = EntryRepository(appDb, createId: createId);
    final start = DateTime(2025, 1, 1);
    for (var index = 0; index < 150; index++) {
      await entries.save(
        EntryInput(
          dateKey: dateKey(start.add(Duration(days: index))),
          moodScore: index % 5 + 1,
          selectedOptionIds: const ['opt-grp-emotions-happy'],
          sliderValues: const {'grp-sleep-quality': 4},
          promptAnswers: const {'prompt-default-worth-doing': 'A useful day'},
          photoRelativePaths: ['photo-$index.jpg'],
        ),
      );
    }

    final backup = await BackupRepository(
      appDb,
    ).export().timeout(const Duration(seconds: 5));
    final exported = backup['entries']! as List<Object?>;
    expect(exported, hasLength(150));
    final first = exported.first! as Map<String, Object?>;
    expect(first['mood_logs'], isNotEmpty);
    expect(first['selections'], isNotEmpty);
    expect(first['slider_values'], isNotEmpty);
    expect(first['prompt_answers'], isNotEmpty);
    expect(first['photos'], isNotEmpty);
  });

  test('photo archive round-trips bytes and rejects invalid files', () async {
    final root = await Directory.systemTemp.createTemp('waymark-archive-test');
    addTearDown(() => root.delete(recursive: true));
    Future<AppDatabase> openArchiveDatabase(String name) => AppDatabase.open(
      factory: databaseFactoryFfi,
      path: '${root.path}/$name.db',
      defaultGroupsJson: seeds,
    );
    final source = await openArchiveDatabase('source');
    final target = await openArchiveDatabase('target');
    final rejected = await openArchiveDatabase('rejected');
    final collisionTarget = await openArchiveDatabase('collision');
    addTearDown(source.close);
    addTearDown(target.close);
    addTearDown(rejected.close);
    addTearDown(collisionTarget.close);
    final sourceDocuments = Directory('${root.path}/source-documents');
    final targetDocuments = Directory('${root.path}/target-documents');
    final rejectedDocuments = Directory('${root.path}/rejected-documents');
    final collisionDocuments = Directory('${root.path}/collision-documents');
    await Directory('${sourceDocuments.path}/photos').create(recursive: true);
    await File(
      '${sourceDocuments.path}/photos/photo.jpg',
    ).writeAsBytes([1, 2, 3]);
    await EntryRepository(source, createId: createId).save(
      const EntryInput(
        dateKey: '2026-01-15',
        content: 'Photo entry',
        photoRelativePaths: ['photo.jpg'],
      ),
    );
    final sourceArchives = ArchiveService(
      BackupRepository(source, createId: createId),
      documentsDirectory: () async => sourceDocuments,
      temporaryDirectory: () async => Directory('${root.path}/source-temp'),
    );
    final archiveFile = await sourceArchives.create();
    final targetArchives = ArchiveService(
      BackupRepository(target, createId: createId),
      documentsDirectory: () async => targetDocuments,
      temporaryDirectory: () async => Directory('${root.path}/target-temp'),
    );
    await targetArchives.import(archiveFile);
    expect(
      await File('${targetDocuments.path}/photos/photo.jpg').readAsBytes(),
      [1, 2, 3],
    );
    expect(
      (await EntryRepository(target).list()).single.content,
      'Photo entry',
    );

    final decoded = ZipDecoder().decodeBytes(await archiveFile.readAsBytes());
    final manifestBytes = List<int>.from(
      decoded.findFile('manifest.json')!.content as List<int>,
    );
    final rejectedArchives = ArchiveService(
      BackupRepository(rejected, createId: createId),
      documentsDirectory: () async => rejectedDocuments,
      temporaryDirectory: () async => Directory('${root.path}/rejected-temp'),
    );
    Future<File> invalidFile(String name, Archive archive) async {
      final file = File('${root.path}/$name.zip');
      await file.writeAsBytes(ZipEncoder().encodeBytes(archive));
      return file;
    }

    final changedManifest = Map<String, Object?>.from(
      jsonDecode(utf8.decode(manifestBytes)) as Map,
    );
    changedManifest['files'] = {
      'photo.jpg': {
        'size': 1,
        'sha256': sha256.convert([9]).toString(),
      },
    };
    final changedActivePhoto = Archive()
      ..addFile(
        ArchiveFile.string('manifest.json', jsonEncode(changedManifest)),
      )
      ..addFile(ArchiveFile.bytes('photo.jpg', [9]));
    final skipped = await targetArchives.import(
      await invalidFile('changed-active-photo', changedActivePhoto),
    );
    expect(skipped.skipped, 1);
    expect(
      await File('${targetDocuments.path}/photos/photo.jpg').readAsBytes(),
      [1, 2, 3],
    );

    final orphanManifest = Map<String, Object?>.from(
      jsonDecode(utf8.decode(manifestBytes)) as Map,
    );
    final orphanData = Map<String, Object?>.from(
      orphanManifest['data']! as Map,
    );
    final orphanEntries = List<Object?>.from(orphanData['entries']! as List);
    final orphanEntry = Map<String, Object?>.from(orphanEntries.single! as Map);
    orphanEntry['photos'] = [
      {'id': 'orphan-photo', 'relative_path': 'orphan.jpg'},
    ];
    orphanEntries[0] = orphanEntry;
    orphanData['entries'] = orphanEntries;
    orphanManifest
      ..['data'] = orphanData
      ..['files'] = {
        'orphan.jpg': {
          'size': 1,
          'sha256': sha256.convert([7]).toString(),
        },
      };
    final skippedOrphan = Archive()
      ..addFile(ArchiveFile.string('manifest.json', jsonEncode(orphanManifest)))
      ..addFile(ArchiveFile.bytes('orphan.jpg', [7]));
    await targetArchives.import(
      await invalidFile('skipped-orphan', skippedOrphan),
    );
    expect(
      await File('${targetDocuments.path}/photos/orphan.jpg').exists(),
      isFalse,
    );

    await Directory(
      '${collisionDocuments.path}/photos',
    ).create(recursive: true);
    await File('${collisionDocuments.path}/photos/owned.jpg').writeAsBytes([4]);
    await EntryRepository(collisionTarget, createId: createId).save(
      const EntryInput(
        dateKey: '2026-01-14',
        photoRelativePaths: ['owned.jpg'],
      ),
    );
    final collisionManifest = Map<String, Object?>.from(
      jsonDecode(utf8.decode(manifestBytes)) as Map,
    );
    final collisionData = Map<String, Object?>.from(
      collisionManifest['data']! as Map,
    );
    final collisionEntries = List<Object?>.from(
      collisionData['entries']! as List,
    );
    final collisionEntry = Map<String, Object?>.from(
      collisionEntries.single! as Map,
    );
    collisionEntry
      ..['id'] = 'cross-entry-collision'
      ..['date_key'] = '2026-01-16'
      ..['photos'] = [
        {'id': 'cross-entry-photo', 'relative_path': 'owned.jpg'},
      ];
    collisionEntries[0] = collisionEntry;
    collisionData['entries'] = collisionEntries;
    collisionManifest
      ..['data'] = collisionData
      ..['files'] = {
        'owned.jpg': {
          'size': 1,
          'sha256': sha256.convert([8]).toString(),
        },
      };
    final collision = Archive()
      ..addFile(
        ArchiveFile.string('manifest.json', jsonEncode(collisionManifest)),
      )
      ..addFile(ArchiveFile.bytes('owned.jpg', [8]));
    final collisionArchives = ArchiveService(
      BackupRepository(collisionTarget, createId: createId),
      documentsDirectory: () async => collisionDocuments,
      temporaryDirectory: () async => Directory('${root.path}/collision-temp'),
    );
    await expectLater(
      collisionArchives.import(await invalidFile('collision', collision)),
      throwsFormatException,
    );
    expect(
      await File('${collisionDocuments.path}/photos/owned.jpg').readAsBytes(),
      [4],
    );

    final missing = Archive()
      ..addFile(ArchiveFile.bytes('manifest.json', manifestBytes));
    await expectLater(
      rejectedArchives.import(await invalidFile('missing', missing)),
      throwsFormatException,
    );

    final corrupt = Archive()
      ..addFile(ArchiveFile.bytes('manifest.json', manifestBytes))
      ..addFile(ArchiveFile.bytes('photo.jpg', [9]));
    await expectLater(
      rejectedArchives.import(await invalidFile('corrupt', corrupt)),
      throwsFormatException,
    );

    final duplicateManifest = Map<String, Object?>.from(
      jsonDecode(utf8.decode(manifestBytes)) as Map,
    );
    final duplicateData = Map<String, Object?>.from(
      duplicateManifest['data']! as Map,
    );
    final duplicateEntries = List<Object?>.from(
      duplicateData['entries']! as List,
    );
    duplicateEntries.add({
      ...Map<String, Object?>.from(duplicateEntries.single! as Map),
      'id': 'duplicate-photo-entry',
      'date_key': '2026-01-16',
    });
    duplicateData['entries'] = duplicateEntries;
    duplicateManifest['data'] = duplicateData;
    final duplicate = Archive()
      ..addFile(
        ArchiveFile.string('manifest.json', jsonEncode(duplicateManifest)),
      )
      ..addFile(ArchiveFile.bytes('photo.jpg', [1, 2, 3]));
    await expectLater(
      rejectedArchives.import(await invalidFile('duplicate', duplicate)),
      throwsFormatException,
    );

    final unsafeManifest = utf8.encode(
      jsonEncode({
        'format': 'waymark-photo-archive',
        'version': 2,
        'data': {
          'version': 3,
          'entries': [
            {
              'id': 'unsafe-entry',
              'date_key': '2026-01-16',
              'occurred_at': '2026-01-16T09:00:00.000Z',
              'photos': [
                {'id': 'unsafe-photo', 'relative_path': '../secret'},
              ],
            },
          ],
        },
      }),
    );
    final unsafe = Archive()
      ..addFile(ArchiveFile.bytes('manifest.json', unsafeManifest));
    await expectLater(
      rejectedArchives.import(await invalidFile('unsafe', unsafe)),
      throwsFormatException,
    );

    final invalidManifest = Map<String, Object?>.from(
      jsonDecode(utf8.decode(manifestBytes)) as Map,
    );
    final invalidData = Map<String, Object?>.from(
      invalidManifest['data']! as Map,
    );
    final invalidEntries = List<Object?>.from(invalidData['entries']! as List);
    invalidEntries[0] = {
      ...Map<String, Object?>.from(invalidEntries[0]! as Map),
      'mood_score': 99,
    };
    invalidData['entries'] = invalidEntries;
    invalidManifest['data'] = invalidData;
    final databaseFailure = Archive()
      ..addFile(
        ArchiveFile.string('manifest.json', jsonEncode(invalidManifest)),
      )
      ..addFile(ArchiveFile.bytes('photo.jpg', [1, 2, 3]));
    await expectLater(
      rejectedArchives.import(
        await invalidFile('database-failure', databaseFailure),
      ),
      throwsFormatException,
    );
    expect(await EntryRepository(rejected).list(), isEmpty);
    expect(
      await File('${rejectedDocuments.path}/photos/photo.jpg').exists(),
      isFalse,
    );

    final oversized = File('${root.path}/oversized.zip');
    final oversizedHandle = await oversized.open(mode: FileMode.write);
    await oversizedHandle.truncate(256 * 1024 * 1024 + 1);
    await oversizedHandle.close();
    await expectLater(
      rejectedArchives.import(oversized),
      throwsFormatException,
    );
  });

  test('settings view model validates backup and Daylio text', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final reminders = _FakeReminderService();
    final viewModel = SettingsViewModel(
      AppDependencies.forDatabase(
        appDb,
        reminders: reminders,
        archives: _FakeArchiveService(appDb),
      ),
    );

    await expectLater(
      viewModel.importBackupText('[]'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'Backup must contain a JSON object.',
        ),
      ),
    );
    await expectLater(
      viewModel.importDaylioCsv('full_date,mood,note\n2026-01-16,good,"oops'),
      throwsFormatException,
    );
    await viewModel.importBackupText('{"version":2,"entries":[]}');
    expect(reminders.cancelCalls, 1);
    await viewModel.importArchive(File('unused.zip'));
    expect(reminders.cancelCalls, 2);
    expect(jsonDecode(await viewModel.exportBackupText()), isA<Map>());
  });

  test('backup v1 merges dates and malformed imports roll back', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final entries = EntryRepository(appDb, createId: createId);
    final backups = BackupRepository(appDb, createId: createId);
    await entries.save(
      const EntryInput(dateKey: '2026-01-15', content: 'Existing note'),
    );
    final summary = await backups.import({
      'version': 1,
      'entries': [
        {
          'id': 'imported-entry',
          'date_key': '2026-01-15',
          'occurred_at': '2026-01-15T18:30:00.000Z',
          'mood_score': 5,
          'note': 'Imported note',
        },
      ],
    });
    expect(summary.merged, 1);
    expect((await entries.list()).single.content, contains('Existing note'));
    expect((await entries.list()).single.content, contains('Imported note'));

    await expectLater(
      backups.import({
        'version': 2,
        'entries': [
          {
            'id': 'valid-before-failure',
            'date_key': '2026-01-16',
            'occurred_at': '2026-01-16T09:00:00.000Z',
            'content': 'Must roll back',
          },
          {
            'id': 'invalid-entry',
            'date_key': '2026-01-17',
            'occurred_at': '2026-01-17T09:00:00.000Z',
            'mood_score': 9,
          },
        ],
      }),
      throwsFormatException,
    );
    expect(
      (await entries.list()).any((entry) => entry.id == 'valid-before-failure'),
      isFalse,
    );
  });

  test('backup restore recovers soft-deleted entries idempotently', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final entries = EntryRepository(appDb, createId: createId);
    final backups = BackupRepository(appDb, createId: createId);
    final saved = await entries.save(
      const EntryInput(
        dateKey: '2026-01-15',
        moodScore: 4,
        content: 'Recover me',
      ),
    );
    final backup = await backups.export();
    await entries.softDelete(saved!.id);
    expect(await entries.get(saved.id), isNull);

    final restored = await backups.import(backup);
    expect(restored.imported, 1);
    expect((await entries.get(saved.id))?.content, 'Recover me');

    Map<String, Object?> copyBackup() =>
        Map<String, Object?>.from(jsonDecode(jsonEncode(backup)) as Map);
    final invalidDate = copyBackup();
    (invalidDate['entries']! as List).first['date_key'] = '2026-02-30';
    await expectLater(backups.import(invalidDate), throwsFormatException);
    final invalidSlider = copyBackup();
    (invalidSlider['entries']! as List).first['slider_values'] = [
      {'group_id': 'grp-sleep-quality', 'value': 99},
    ];
    await expectLater(backups.import(invalidSlider), throwsFormatException);

    final repeated = await backups.import(backup);
    expect(repeated.skipped, 1);
    expect(await entries.list(), hasLength(1));
  });

  test(
    'backup rejects impossible dates and invalid sliders atomically',
    () async {
      final appDb = await open();
      addTearDown(appDb.close);
      final entries = EntryRepository(appDb);
      final backups = BackupRepository(appDb);

      Future<void> rejects(String suffix, Map<String, Object?> invalid) async {
        await expectLater(
          backups.import({
            'version': 2,
            'entries': [
              {
                'id': 'valid-before-$suffix',
                'date_key': '2026-01-16',
                'occurred_at': '2026-01-16T09:00:00.000Z',
                'content': 'Must roll back',
              },
              invalid,
            ],
          }),
          throwsFormatException,
        );
        expect(
          (await entries.list()).any(
            (entry) => entry.id == 'valid-before-$suffix',
          ),
          isFalse,
        );
      }

      await rejects('date', {
        'id': 'invalid-date',
        'date_key': '2026-02-30',
        'occurred_at': '2026-02-28T09:00:00.000Z',
      });
      await rejects('slider-type', {
        'id': 'invalid-slider-type',
        'date_key': '2026-01-17',
        'occurred_at': '2026-01-17T09:00:00.000Z',
        'slider_values': [
          {'group_id': 'grp-sleep-quality', 'value': 'high'},
        ],
      });
      await rejects('slider-range', {
        'id': 'invalid-slider-range',
        'date_key': '2026-01-18',
        'occurred_at': '2026-01-18T09:00:00.000Z',
        'slider_values': [
          {'group_id': 'grp-sleep-quality', 'value': 99},
        ],
      });
      expect(await entries.list(), isEmpty);
    },
  );

  test('backup rejects malformed health snapshots atomically', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final backups = BackupRepository(appDb);

    await expectLater(
      backups.import({
        'version': 2,
        'entries': [
          {
            'id': 'valid-before-invalid-health',
            'date_key': '2026-01-16',
            'occurred_at': '2026-01-16T09:00:00.000Z',
            'health_steps': 4200,
          },
          {
            'id': 'invalid-health',
            'date_key': '2026-01-17',
            'occurred_at': '2026-01-17T09:00:00.000Z',
            'health_steps': 'many',
          },
        ],
      }),
      throwsFormatException,
    );
    expect(await EntryRepository(appDb).list(), isEmpty);
  });

  test('backup import disables device-bound integrations', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final settings = SettingsRepository(appDb);

    await BackupRepository(appDb).import({
      'version': 3,
      'entries': [],
      'bio': {'name': null, 'dateOfBirth': null, 'gender': null},
      'preferences': [
        for (final key in [
          'reminder_enabled',
          'health_enabled',
          'weather_enabled',
        ])
          {
            'key': key,
            'value': 'true',
            'updated_at': '2026-01-01T00:00:00.000Z',
          },
        {
          'key': 'reminder_time',
          'value': '21:30',
          'updated_at': '2026-01-01T00:00:00.000Z',
        },
      ],
    });

    expect(await settings.preference('reminder_enabled'), 'false');
    expect(await settings.preference('health_enabled'), 'false');
    expect(await settings.preference('weather_enabled'), 'false');
    expect(await settings.preference('reminder_time'), '21:30');
  });

  test('backup v3 validates and atomically restores Bio', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final settings = SettingsRepository(appDb);
    final backups = BackupRepository(appDb);

    for (final invalid in <Object?>[
      null,
      const [],
      {'name': 42},
      {'dateOfBirth': '2024-02-30'},
      {'dateOfBirth': '2999-01-01'},
    ]) {
      await expectLater(
        backups.import({'version': 3, 'entries': [], 'bio': invalid}),
        throwsFormatException,
      );
    }

    await settings.setPreference('bio_date_of_birth', '2024-02-30');
    expect(
      (await backups.export())['bio'],
      containsPair('dateOfBirth', isNull),
    );

    await backups.import({
      'version': 3,
      'entries': [],
      'bio': {
        'name': 'Alex',
        'dateOfBirth': '2000-02-29',
        'gender': 'Non-binary',
      },
      'preferences': [
        {
          'key': 'bio_name',
          'value': 'Ignored',
          'updated_at': '2026-01-01T00:00:00.000Z',
        },
      ],
    });
    expect(await settings.preference('bio_name'), 'Alex');
    expect(await settings.preference('bio_date_of_birth'), '2000-02-29');

    await settings.setPreference('theme', 'dark');
    await expectLater(
      backups.import({
        'version': 3,
        'bio': {'name': 'Must roll back', 'dateOfBirth': null, 'gender': null},
        'preferences': [
          {
            'key': 'theme',
            'value': 'light',
            'updated_at': '2026-01-01T00:00:00.000Z',
          },
        ],
        'entries': [
          {
            'id': 'invalid-bio-transaction-entry',
            'date_key': '2026-01-17',
            'occurred_at': '2026-01-17T09:00:00.000Z',
            'mood_score': 9,
          },
        ],
      }),
      throwsFormatException,
    );
    expect(await settings.preference('bio_name'), 'Alex');
    expect(await settings.preference('theme'), 'dark');
  });

  test('Daylio import creates mappings and skips exact duplicates', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final importer = DaylioImportService(appDb, createId: createId);
    const csv =
        'full_date,date,weekday,time,mood,activities,scales,note_title,note\n'
        '2026-01-16,Jan 16,Friday,08:30,great,"Walking|Board games","Energy: High 4/5",Morning,"<p>Hello, <b>world</b></p>"';
    final rows = parseDaylioCsv(csv);
    expect(rows.single.mood, 5);
    expect(rows.single.scales.single.value, 4);
    expect(rows.single.note, 'Hello, **world**');

    final first = await importer.importRows(rows);
    final second = await importer.importRows(rows);
    expect(first.imported, 1);
    expect(first.newOptionsCreated, 1);
    expect(first.newGroupsCreated, 2);
    expect(second.skipped, 1);
    final entry = (await EntryRepository(appDb).list()).single;
    final hydrated = await EntryRepository(appDb).get(entry.id);
    expect(
      hydrated!.selectedOptions.map((option) => option.name),
      containsAll(['Walking', 'Board games']),
    );
    expect(hydrated.sliderValues.single.value, 4);
  });

  test(
    'reminder preferences reschedule and handle permission denial',
    () async {
      final appDb = await open();
      addTearDown(appDb.close);
      final reminders = _FakeReminderService();
      final viewModel = SettingsViewModel(
        AppDependencies.forDatabase(appDb, reminders: reminders),
      );
      addTearDown(viewModel.dispose);
      await viewModel.load();

      await viewModel.setReminderPreference('reminder_time', '21:30');
      await viewModel.toggleReminder(true);
      expect(viewModel.pref('reminder_enabled'), 'true');
      expect(reminders.initializeCalls, 1);
      expect(reminders.scheduleCalls, 1);
      expect(reminders.lastHour, 21);
      expect(reminders.lastMinute, 30);

      await viewModel.setReminderPreference(
        'reminder_title',
        'Evening check-in',
      );
      expect(reminders.scheduleCalls, 2);
      expect(reminders.lastTitle, 'Evening check-in');

      await viewModel.toggleReminder(false);
      expect(viewModel.pref('reminder_enabled'), 'false');
      expect(reminders.cancelCalls, 1);

      final denied = _FakeReminderService(permissionGranted: false);
      final deniedViewModel = SettingsViewModel(
        AppDependencies.forDatabase(appDb, reminders: denied),
      );
      addTearDown(deniedViewModel.dispose);
      await deniedViewModel.load();
      await deniedViewModel.toggleReminder(true);
      expect(deniedViewModel.pref('reminder_enabled'), 'false');
      expect(
        deniedViewModel.platformMessage,
        'Notification permission was not granted.',
      );
      expect(denied.scheduleCalls, 0);
    },
  );

  test('photo paths reuse the documents directory lookup', () async {
    final directory = await Directory.systemTemp.createTemp(
      'waymark-photo-path-test',
    );
    addTearDown(() => directory.delete(recursive: true));
    var directoryCalls = 0;
    final photos = PhotoService(
      documentsDirectory: () async {
        directoryCalls++;
        if (directoryCalls == 1) throw StateError('Temporary path failure');
        return directory;
      },
    );

    await expectLater(photos.filePath('first.jpg'), throwsStateError);
    final first = photos.filePath('first.jpg');
    final repeated = photos.filePath('first.jpg');

    expect(identical(first, repeated), isTrue);
    expect(await first, '${directory.path}/photos/first.jpg');
    expect(
      await photos.filePath('second.jpg'),
      '${directory.path}/photos/second.jpg',
    );
    expect(directoryCalls, 2);
    await expectLater(photos.filePath('../secret.jpg'), throwsFormatException);
  });

  test('settings reset removes database, photos, PIN, and reminders', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    final directory = await Directory.systemTemp.createTemp(
      'waymark-reset-test',
    );
    addTearDown(() => directory.delete(recursive: true));
    final photoRoot = Directory('${directory.path}/photos');
    await photoRoot.create();
    await File('${photoRoot.path}/private.jpg').writeAsBytes([1, 2, 3]);
    await EntryRepository(
      appDb,
      createId: createId,
    ).save(const EntryInput(dateKey: '2026-01-15', moodScore: 4));
    final pin = _FakePinService();
    final reminders = _FakeReminderService();
    final dependencies = AppDependencies.forDatabase(
      appDb,
      photos: PhotoService(documentsDirectory: () async => directory),
      pin: pin,
      reminders: reminders,
    );
    final viewModel = SettingsViewModel(dependencies);
    addTearDown(viewModel.dispose);

    expect(await viewModel.reset(), isTrue);
    expect(await EntryRepository(appDb).list(), isEmpty);
    expect((await SettingsRepository(appDb).groups()).length, 16);
    expect(await photoRoot.exists(), isFalse);
    expect(pin.clearCalled, isTrue);
    expect(reminders.cancelCalled, isTrue);
    expect(viewModel.pinEnabled, isFalse);
    expect(viewModel.platformMessage, 'All local Waymark data was deleted.');
  });

  test('settings reset reports incomplete platform cleanup', () async {
    final appDb = await open();
    addTearDown(appDb.close);
    await EntryRepository(
      appDb,
      createId: createId,
    ).save(const EntryInput(dateKey: '2026-01-15', moodScore: 4));
    final pin = _FakePinService();
    final reminders = _FakeReminderService();
    final viewModel = SettingsViewModel(
      AppDependencies.forDatabase(
        appDb,
        photos: _FailingClearPhotoService(),
        pin: pin,
        reminders: reminders,
      ),
    );
    addTearDown(viewModel.dispose);

    expect(await viewModel.reset(), isFalse);
    expect((await EntryRepository(appDb).list()), isNotEmpty);
    expect(reminders.cancelCalled, isTrue);
    expect(pin.clearCalled, isFalse);
    expect(
      viewModel.platformMessage,
      'Some local data could not be deleted. Please try again.',
    );
  });

  test('file database survives reopen and reset reseeds defaults', () async {
    final directory = await Directory.systemTemp.createTemp('waymark-db-test');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/waymark.db';
    var appDb = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
      defaultGroupsJson: seeds,
    );
    await EntryRepository(
      appDb,
      createId: createId,
    ).save(const EntryInput(dateKey: '2026-01-15', moodScore: 4));
    await appDb.close();

    appDb = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
      defaultGroupsJson: seeds,
    );
    expect((await EntryRepository(appDb).list()).length, 1);
    await appDb.reset();
    expect((await EntryRepository(appDb).list()), isEmpty);
    expect((await SettingsRepository(appDb).groups()).length, 16);
    await appDb.close();
  });
}

class _CountingWeatherService extends WeatherService {
  var currentCalls = 0;

  @override
  Future<WeatherSnapshot?> current() async {
    currentCalls++;
    return const WeatherSnapshot(21, 0, 'Clear');
  }
}

class _DeniedHealthService extends HealthService {
  @override
  Future<bool> authorize() async => false;
}

class _UnavailableWeatherService extends WeatherService {
  @override
  Future<WeatherSnapshot?> current() async => null;
}

class _FailingWeatherService extends WeatherService {
  @override
  Future<WeatherSnapshot?> current() async => throw StateError('offline');
}

class _NeverWeatherService extends WeatherService {
  @override
  Future<WeatherSnapshot?> current() => Completer<WeatherSnapshot?>().future;
}

class _FailingHealthDayService extends HealthService {
  @override
  Future<HealthSummary?> day(DateTime day) async =>
      throw StateError('Health unavailable');
}

class _CountingHealthService extends HealthService {
  var authorizationCalls = 0;
  var dayCalls = 0;

  @override
  Future<bool> authorize() async {
    authorizationCalls++;
    return true;
  }

  @override
  Future<HealthSummary?> day(DateTime day) async {
    dayCalls++;
    return const HealthSummary(
      steps: 8420,
      activeCalories: 356,
      distanceMeters: 6100,
      workouts: 1,
    );
  }
}

class _FakeHealth extends Health {
  _FakeHealth(
    this.points, {
    this.distanceType = HealthDataType.DISTANCE_WALKING_RUNNING,
    this.permissionResult,
  });

  final List<HealthDataPoint> points;
  final HealthDataType distanceType;
  final bool? permissionResult;
  var configureCalls = 0;
  var permissionChecks = 0;
  var authorizationCalls = 0;
  List<HealthDataType>? checkedTypes;
  List<HealthDataType>? authorizationTypes;
  List<HealthDataType>? readTypes;
  DateTime? readStart;
  DateTime? readEnd;

  @override
  Future<void> configure() async => configureCalls++;

  @override
  bool isDataTypeAvailable(HealthDataType type) =>
      type != HealthDataType.DISTANCE_DELTA &&
          type != HealthDataType.DISTANCE_WALKING_RUNNING ||
      type == distanceType;

  @override
  Future<bool?> hasPermissions(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async {
    permissionChecks++;
    checkedTypes = List.of(types);
    return permissionResult;
  }

  @override
  Future<bool> requestAuthorization(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async {
    authorizationCalls++;
    authorizationTypes = List.of(types);
    return true;
  }

  @override
  Future<List<HealthDataPoint>> getHealthDataFromTypes({
    required List<HealthDataType> types,
    Map<HealthDataType, HealthDataUnit>? preferredUnits,
    required DateTime startTime,
    required DateTime endTime,
    List<RecordingMethod> recordingMethodsToFilter = const [],
  }) async {
    readTypes = List.of(types);
    readStart = startTime;
    readEnd = endTime;
    return points;
  }
}

class _FakePhotoService extends PhotoService {
  List<String> nextPick = [];
  final deleted = <String>[];

  @override
  Future<List<String>> pick({bool camera = false}) async => nextPick;

  @override
  Future<void> delete(String relativePath) async => deleted.add(relativePath);
}

class _FailingClearPhotoService extends PhotoService {
  @override
  Future<void> clear() async =>
      throw FileSystemException('Photo cleanup failed');
}

class _FakePinService extends PinService {
  bool active = true;
  bool clearCalled = false;

  @override
  Future<bool> get enabled async => active;

  @override
  Future<void> clear() async {
    clearCalled = true;
    active = false;
  }
}

class _FakeArchiveService extends ArchiveService {
  _FakeArchiveService(AppDatabase database) : super(BackupRepository(database));

  @override
  Future<BackupImportSummary> import(File file) async =>
      const BackupImportSummary(imported: 0, merged: 0, skipped: 0);
}

class _FakeReminderService extends ReminderService {
  _FakeReminderService({this.permissionGranted = true});

  final bool permissionGranted;
  int initializeCalls = 0;
  int cancelCalls = 0;
  int scheduleCalls = 0;
  int? lastHour;
  int? lastMinute;
  String? lastTitle;
  bool get cancelCalled => cancelCalls > 0;

  @override
  Future<void> initialize() async => initializeCalls++;

  @override
  Future<bool> requestPermission() async => permissionGranted;

  @override
  Future<void> cancel() async => cancelCalls++;

  @override
  Future<void> schedule({
    required int hour,
    required int minute,
    required String title,
    required String body,
  }) async {
    scheduleCalls++;
    lastHour = hour;
    lastMinute = minute;
    lastTitle = title;
  }
}

class _RecordingReminderService extends ReminderService {
  int cancelCalls = 0;
  tz.TZDateTime? date;
  DateTimeComponents? components;
  String? title;
  String? body;

  @override
  Future<void> cancel() async => cancelCalls++;

  @override
  Future<void> scheduleNotification({
    required tz.TZDateTime date,
    required DateTimeComponents components,
    required String title,
    required String body,
  }) async {
    this.date = date;
    this.components = components;
    this.title = title;
    this.body = body;
  }
}

HealthDataPoint _healthPoint(
  HealthDataType type,
  num value,
  HealthDataUnit unit,
) => HealthDataPoint(
  uuid: type.name,
  value: NumericHealthValue(numericValue: value),
  type: type,
  unit: unit,
  dateFrom: DateTime(2026, 1, 15),
  dateTo: DateTime(2026, 1, 15, 1),
  sourcePlatform: HealthPlatformType.appleHealth,
  sourceDeviceId: 'device',
  sourceId: 'source',
  sourceName: 'Health',
);
