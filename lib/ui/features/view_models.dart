import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_dependencies.dart';
import '../../app/constants.dart';
import '../../data/database/date_utils.dart';
import '../../data/repositories/analytics_repository.dart';
import '../../data/repositories/entry_repository.dart';
import '../../data/services/platform_services.dart';
import '../../domain/models/models.dart';

mixin LoadableViewModel on ChangeNotifier {
  bool loading = false;
  String? error;

  Future<void> run(Future<void> Function() action) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } catch (caught) {
      error = caught.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }
}

DateTime _monthStart(DateTime value) => DateTime(value.year, value.month);
DateTime _monthEnd(DateTime value) => DateTime(value.year, value.month + 1, 0);

class TodayViewModel extends ChangeNotifier with LoadableViewModel {
  TodayViewModel(
    this.dependencies, {
    this.contextTimeout = const Duration(seconds: 5),
  });
  final AppDependencies dependencies;
  final Duration contextTimeout;
  MoodEntry? todayEntry;
  bool loggingMood = false;
  String? moodLogMessage;
  List<MoodEntry> recent = [];
  List<Goal> goals = [];
  MoodSummary summary = const MoodSummary(
    totalEntries: 0,
    averageMood: 0,
    bestMood: 0,
    currentStreak: 0,
  );

  Future<void> load() => run(() async {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month);
    final nextMonth = DateTime(now.year, now.month + 1);
    todayEntry = await dependencies.entries.getByDate(todayKey(now));
    recent = await dependencies.entries.list(
      startDate: dateKey(monthStart),
      endDate: dateKey(nextMonth.subtract(const Duration(days: 1))),
      limit: 31,
    );
    goals = await dependencies.goals.list();
    summary = await dependencies.analytics.summary(days: 7);
  });

  Future<bool> logMood(int score) async {
    if (loggingMood) return false;
    loggingMood = true;
    moodLogMessage = 'Saving mood…';
    notifyListeners();
    final now = DateTime.now();
    final key = todayKey(now);
    try {
      await dependencies.entries.save(
        EntryInput(dateKey: key, moodScore: score),
      );
    } on Object catch (error) {
      debugPrint('Mood save failed: $error');
      moodLogMessage = 'Mood could not be saved. Try again.';
      loggingMood = false;
      notifyListeners();
      return false;
    }

    WeatherSnapshot? weather;
    HealthSummary? health;
    var contextFailed = false;
    final loads = <Future<void>>[];
    if (await dependencies.settings.preference('weather_enabled') == 'true') {
      loads.add(() async {
        try {
          weather = await dependencies.weather.current().timeout(
            contextTimeout,
          );
        } on Object catch (error) {
          contextFailed = true;
          debugPrint('Weather capture failed: $error');
        }
      }());
    }
    if (await dependencies.settings.preference('health_enabled') == 'true') {
      loads.add(() async {
        try {
          health = await dependencies.health.day(now).timeout(contextTimeout);
        } on Object catch (error) {
          contextFailed = true;
          debugPrint('Health capture failed: $error');
        }
      }());
    }
    await Future.wait(loads);
    if (weather != null || health != null) {
      try {
        await dependencies.entries.save(
          EntryInput(
            dateKey: key,
            weatherTempC: weather?.temperatureC,
            weatherCode: weather?.code,
            weatherCondition: weather?.condition,
            health: health,
          ),
        );
      } on Object catch (error) {
        contextFailed = true;
        debugPrint('Mood context save failed: $error');
      }
    }
    await load();
    moodLogMessage = contextFailed
        ? 'Mood saved without optional context.'
        : 'Mood saved.';
    loggingMood = false;
    notifyListeners();
    return true;
  }
}

class JournalViewModel extends ChangeNotifier with LoadableViewModel {
  JournalViewModel(this.dependencies, {DateTime? now}) {
    currentMonth = _monthStart(now ?? DateTime.now());
    selectedMonth = currentMonth;
  }
  final AppDependencies dependencies;
  late final DateTime currentMonth;
  late DateTime selectedMonth;
  List<MoodEntry> entries = [];
  String query = '';
  bool importantOnly = false;
  Timer? _debounce;

  bool get canGoNext => selectedMonth.isBefore(currentMonth);

  Future<void> load() => run(() async {
    entries = await dependencies.entries.list(
      query: query,
      importantOnly: importantOnly,
      startDate: dateKey(selectedMonth),
      endDate: dateKey(_monthEnd(selectedMonth)),
      limit: 31,
    );
  });

  Future<void> previousMonth() async {
    selectedMonth = DateTime(selectedMonth.year, selectedMonth.month - 1);
    await load();
  }

  Future<void> nextMonth() async {
    if (!canGoNext) return;
    selectedMonth = DateTime(selectedMonth.year, selectedMonth.month + 1);
    await load();
  }

  void search(String value) {
    query = value;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), load);
  }

  Future<void> setImportantOnly(bool value) async {
    importantOnly = value;
    await load();
  }

  Future<void> delete(String id) async {
    await dependencies.entries.softDelete(id);
    await load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

class GoalsViewModel extends ChangeNotifier with LoadableViewModel {
  GoalsViewModel(this.dependencies);
  final AppDependencies dependencies;
  List<Goal> goals = [];
  List<EntryGroup> groups = [];

  List<GroupOption> get linkOptions => [
    for (final group in groups) ...group.options,
  ];

  Future<void> load() => run(() async {
    goals = await dependencies.goals.list();
    groups = await dependencies.settings.groups();
  });

  Future<void> save({
    String? id,
    required String title,
    String? description,
    required int frequency,
    List<String> options = const [],
  }) async {
    await dependencies.goals.save(
      id: id,
      title: title,
      description: description,
      frequencyPerWeek: frequency,
      activityOptionIds: options,
    );
    await load();
  }

  Future<void> toggle(String id) async {
    await dependencies.goals.toggle(id);
    await load();
  }

  Future<void> delete(String id) async {
    await dependencies.goals.delete(id);
    await load();
  }
}

class EditorViewModel extends ChangeNotifier with LoadableViewModel {
  EditorViewModel(this.dependencies, {this.entryId, this.initialDateKey});
  final AppDependencies dependencies;
  final String? entryId;
  final String? initialDateKey;
  MoodEntry? entry;
  List<EntryGroup> groups = [];
  List<Prompt> prompts = [];
  List<String> photoRelativePaths = [];
  String moodIconSet = 'facial';
  bool healthEnabled = false;
  bool weatherEnabled = false;
  HealthSummary? health;
  WeatherSnapshot? weather;
  String? contextMessage;
  String journalPlaceholderText =
      preferenceDefaults['journal_placeholder_text']!;
  Timer? _autosave;
  final _newPhotoPaths = <String>{};
  final _removedPhotoPaths = <String>{};

  Future<void> load() => run(() async {
    entry = entryId == null
        ? await dependencies.entries.getByDate(initialDateKey ?? todayKey())
        : await dependencies.entries.get(entryId!);
    groups = await dependencies.settings.groups();
    prompts = await dependencies.settings.prompts();
    moodIconSet = await dependencies.settings.preference(
      'mood_icon_set',
      fallback: 'facial',
    );
    healthEnabled =
        await dependencies.settings.preference('health_enabled') == 'true';
    weatherEnabled =
        await dependencies.settings.preference('weather_enabled') == 'true';
    await loadContext(entry?.dateKey ?? initialDateKey ?? todayKey());
    journalPlaceholderText = await dependencies.settings.preference(
      'journal_placeholder_text',
      fallback: preferenceDefaults['journal_placeholder_text']!,
    );
    photoRelativePaths = [
      for (final photo in entry?.photos ?? const <EntryPhoto>[])
        photo.relativePath,
    ];
  });

  Future<void> loadContext(String dateKey) async {
    contextMessage = null;
    final date = DateTime.tryParse(dateKey) ?? DateTime.now();
    if (healthEnabled) {
      health = await dependencies.health.day(date) ?? entry?.health;
    }
    if (weatherEnabled) {
      if (entry?.weatherTempC != null) {
        weather = WeatherSnapshot(
          entry!.weatherTempC!,
          entry!.weatherCode ?? 0,
          entry!.weatherCondition ?? 'Weather',
        );
      }
      if (dateKey == todayKey()) {
        try {
          weather = await dependencies.weather.current() ?? weather;
          if (weather == null) {
            contextMessage = 'Location access is required to attach weather.';
          }
        } on Object {
          if (weather == null) {
            contextMessage = 'Current weather could not be loaded.';
          }
        }
      }
    }
    notifyListeners();
  }

  Future<void> attachPhoto({bool camera = false}) async {
    try {
      final photos = await dependencies.photos.pick(camera: camera);
      if (photos.isEmpty) return;
      final additions = photos
          .where((photo) => !photoRelativePaths.contains(photo))
          .toList();
      _newPhotoPaths.addAll(additions);
      photoRelativePaths = [...photoRelativePaths, ...additions];
      notifyListeners();
    } catch (caught) {
      error = caught.toString();
      notifyListeners();
    }
  }

  Future<String> photoPath(String relativePath) =>
      dependencies.photos.filePath(relativePath);

  Future<void> removePhoto(String relativePath) async {
    try {
      if (_newPhotoPaths.remove(relativePath)) {
        await dependencies.photos.delete(relativePath);
      } else {
        _removedPhotoPaths.add(relativePath);
      }
      photoRelativePaths = [
        for (final photo in photoRelativePaths)
          if (photo != relativePath) photo,
      ];
      notifyListeners();
    } catch (caught) {
      error = caught.toString();
      notifyListeners();
    }
  }

  void scheduleSave(EntryInput input) {
    _autosave?.cancel();
    _autosave = Timer(const Duration(milliseconds: 650), () => save(input));
  }

  Future<MoodEntry?> save(EntryInput input) async {
    _autosave?.cancel();
    final saved = await dependencies.entries.save(
      input,
      id: entry?.id ?? entryId,
    );
    if (saved == null) return null;
    entry = saved;
    photoRelativePaths = [for (final photo in saved.photos) photo.relativePath];
    _newPhotoPaths.clear();
    for (final path in _removedPhotoPaths.toList()) {
      await dependencies.photos.delete(path);
      _removedPhotoPaths.remove(path);
    }
    notifyListeners();
    return saved;
  }

  Future<void> flush(EntryInput input) async {
    await save(input);
  }

  Future<void> discardUnsavedPhotos() async {
    for (final path in _newPhotoPaths.toList()) {
      await dependencies.photos.delete(path);
      _newPhotoPaths.remove(path);
    }
  }

  @override
  void dispose() {
    _autosave?.cancel();
    unawaited(discardUnsavedPhotos());
    super.dispose();
  }
}

class InsightsViewModel extends ChangeNotifier with LoadableViewModel {
  InsightsViewModel(this.dependencies, {DateTime? now}) {
    _now = now ?? DateTime.now();
    currentMonth = _monthStart(_now);
    selectedMonth = currentMonth;
  }
  final AppDependencies dependencies;
  late final DateTime _now;
  late final DateTime currentMonth;
  late DateTime selectedMonth;
  AnalyticsOverview overview = const AnalyticsOverview(
    totalEntries: 0,
    moodDays: 0,
    checkIns: 0,
    averageMood: 0,
    bestMood: 0,
    currentStreak: 0,
  );
  Map<int, int> distribution = {
    for (var score = 1; score <= 5; score++) score: 0,
  };
  List<TrendPoint> trend = [];
  List<MonthlySummary> monthly = [];
  List<FactorInsight> factors = [];
  WeeklyDigest digest = const WeeklyDigest();
  List<CalendarMood> calendar = [];
  String? recentMoodComparison;
  String moodIconSetId = 'facial';
  bool streakEnabled = true;

  bool get canGoNext => selectedMonth.isBefore(currentMonth);

  List<FactorInsight> get positiveAssociations =>
      [...factors]..sort((a, b) => b.averageMood.compareTo(a.averageMood));
  List<FactorInsight> get negativeAssociations =>
      [...factors]..sort((a, b) => a.averageMood.compareTo(b.averageMood));

  Future<void> load() => run(() async {
    final end = selectedMonth == currentMonth ? _now : _monthEnd(selectedMonth);
    final endKey = dateKey(end);
    final days = end.day;
    overview = await dependencies.analytics.overview(days: days, today: endKey);
    distribution = await dependencies.analytics.moodDistribution(
      days: days,
      today: endKey,
    );
    trend = await dependencies.analytics.moodTrend(days: days, today: endKey);
    monthly = await dependencies.analytics.monthlySummaries(
      days: days,
      today: endKey,
    );
    factors = await dependencies.analytics.activityAssociations(
      days: days,
      today: endKey,
    );
    digest = await dependencies.analytics.weeklyDigest(today: endKey);
    calendar = await dependencies.analytics.calendarMonth(today: endKey);
    final recent = trend.length <= 7 ? trend : trend.sublist(trend.length - 7);
    final recentMoods = recent.map((point) => point.mood).whereType<double>();
    recentMoodComparison = recentMoods.length < 7
        ? null
        : _baselineComparison(
            recentMoods.reduce((a, b) => a + b) / recentMoods.length,
            overview.averageMood,
          );
    moodIconSetId = await dependencies.settings.preference(
      'mood_icon_set',
      fallback: 'facial',
    );
    streakEnabled =
        await dependencies.settings.preference(
          'streak_enabled',
          fallback: 'true',
        ) !=
        'false';
  });

  Future<void> previousMonth() async {
    selectedMonth = DateTime(selectedMonth.year, selectedMonth.month - 1);
    await load();
  }

  Future<void> nextMonth() async {
    if (!canGoNext) return;
    selectedMonth = DateTime(selectedMonth.year, selectedMonth.month + 1);
    await load();
  }
}

String _baselineComparison(double recent, double baseline) {
  final delta = recent - baseline;
  if (delta.abs() < .3) return 'about the same as your usual lately';
  return delta > 0
      ? 'a bit above your usual lately'
      : 'a bit below your usual lately';
}

class SettingsViewModel extends ChangeNotifier with LoadableViewModel {
  SettingsViewModel(this.dependencies);
  final AppDependencies dependencies;
  List<EntryGroup> groups = [];
  List<Prompt> prompts = [];
  final preferences = <String, String>{};
  bool pinEnabled = false;
  String? platformMessage;

  Future<void> load() => run(() async {
    groups = await dependencies.settings.groups();
    prompts = await dependencies.settings.prompts();
    for (final entry in preferenceDefaults.entries) {
      preferences[entry.key] = await dependencies.settings.preference(
        entry.key,
        fallback: entry.value,
      );
    }
    try {
      pinEnabled = await dependencies.pin.enabled;
    } on Object {
      platformMessage = 'Secure PIN storage is unavailable on this device.';
    }
  });

  String pref(String key) => preferences[key] ?? preferenceDefaults[key] ?? '';

  ThemeMode get themeMode => switch (pref('theme')) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  Future<void> set(String key, String value) async {
    await dependencies.settings.setPreference(key, value);
    preferences[key] = value;
    notifyListeners();
  }

  Future<void> addPrompt(String question) async {
    await dependencies.settings.addPrompt(question);
    await load();
  }

  Future<void> updatePrompt(String id, String question) async {
    await dependencies.settings.updatePrompt(id, question: question);
    await load();
  }

  Future<void> deletePrompt(String id) async {
    await dependencies.settings.deletePrompt(id);
    await load();
  }

  Future<void> addOption(String groupId, String name) async {
    await dependencies.settings.addOption(groupId, name);
    await load();
  }

  Future<void> updateOption(String id, String name) async {
    await dependencies.settings.updateOption(id, name: name);
    await load();
  }

  Future<void> deleteOption(String id) async {
    await dependencies.settings.deleteOption(id);
    await load();
  }

  Future<void> addSlider({
    required String name,
    required int min,
    required int max,
    List<String>? labels,
    String? color,
    String icon = 'Target',
  }) async {
    await dependencies.settings.addSlider(
      name: name,
      min: min,
      max: max,
      labels: labels,
      color: color,
      icon: icon,
    );
    await load();
  }

  Future<void> updateSlider(
    String id, {
    required String name,
    required int min,
    required int max,
    List<String>? labels,
    String? color,
    String? icon,
  }) async {
    await dependencies.settings.updateGroup(
      id,
      name: name,
      sliderMin: min,
      sliderMax: max,
      sliderLabels: labels,
      color: color,
      icon: icon,
    );
    await load();
  }

  Future<void> deleteSlider(String id) async {
    await dependencies.settings.deleteGroup(id);
    await load();
  }

  Future<void> styleGroup(String id, {String? color, String? icon}) async {
    await dependencies.settings.updateGroup(id, color: color, icon: icon);
    await load();
  }

  Future<void> styleOption(String id, String name, String icon) async {
    await dependencies.settings.updateOption(id, name: name, icon: icon);
    await load();
  }

  Future<String> exportBackupText() async => const JsonEncoder.withIndent(
    '  ',
  ).convert(await dependencies.backups.export());

  Future<void> importBackupText(String text) async {
    final backup = jsonDecode(text);
    if (backup is! Map) {
      throw const FormatException('Backup must contain a JSON object.');
    }
    await dependencies.backups.import(Map<String, Object?>.from(backup));
    await dependencies.reminders.cancel();
    await load();
  }

  Future<void> importArchive(File file) async {
    await dependencies.archives.import(file);
    await dependencies.reminders.cancel();
    await load();
  }

  Future<void> importDaylioCsv(String text) async {
    await dependencies.daylio.importCsv(text);
    await load();
  }

  Future<void> deleteGroupsAndActivities() async {
    await dependencies.settings.deleteGroupsAndActivities();
    await load();
  }

  Future<void> setPin(String pin) async {
    await dependencies.pin.set(pin);
    pinEnabled = true;
    platformMessage = null;
    notifyListeners();
  }

  Future<bool> removePin(String pin) async {
    if (!await dependencies.pin.verify(pin)) return false;
    await dependencies.pin.clear();
    pinEnabled = false;
    platformMessage = null;
    notifyListeners();
    return true;
  }

  Future<void> setReminderPreference(String key, String value) async {
    if (key == 'reminder_time') {
      final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value);
      final hour = int.tryParse(match?.group(1) ?? '');
      final minute = int.tryParse(match?.group(2) ?? '');
      if (hour == null || minute == null || hour > 23 || minute > 59) {
        platformMessage = 'Use a valid time such as 20:00.';
        notifyListeners();
        return;
      }
    }
    await set(key, value);
    if (pref('reminder_enabled') == 'true') await toggleReminder(true);
  }

  Future<void> toggleReminder(bool enabled) async {
    platformMessage = null;
    try {
      await dependencies.reminders.initialize();
      if (!enabled) {
        await dependencies.reminders.cancel();
        await set('reminder_enabled', 'false');
        return;
      }
      if (!await dependencies.reminders.requestPermission()) {
        platformMessage = 'Notification permission was not granted.';
        await set('reminder_enabled', 'false');
        return;
      }
      final parts = (await dependencies.settings.preference(
        'reminder_time',
        fallback: '20:00',
      )).split(':');
      await dependencies.reminders.schedule(
        hour: int.parse(parts[0]),
        minute: int.parse(parts[1]),
        title: await dependencies.settings.preference(
          'reminder_title',
          fallback: "How's your day going?",
        ),
        body: await dependencies.settings.preference(
          'reminder_body',
          fallback: 'Take a moment to log your mood in Waymark.',
        ),
      );
      await set('reminder_enabled', 'true');
    } on Object {
      platformMessage = 'Reminders are unavailable on this device.';
      await set('reminder_enabled', 'false');
    }
  }

  Future<void> toggleWeather(bool enabled) async {
    platformMessage = enabled
        ? "Weather is enabled and will be checked while editing today's entry."
        : null;
    await set('weather_enabled', '$enabled');
  }

  Future<void> toggleHealth(bool enabled) async {
    platformMessage = null;
    if (!enabled) {
      await set('health_enabled', 'false');
      return;
    }
    if (!await dependencies.health.authorize()) {
      platformMessage =
          'Health access could not be enabled. Check health permissions and try again.';
      await set('health_enabled', 'false');
      return;
    }
    platformMessage = 'Health is enabled for new and edited entries.';
    await set('health_enabled', 'true');
  }

  Future<bool> reset() async {
    platformMessage = null;
    notifyListeners();
    try {
      await dependencies.reminders.cancel();
      await dependencies.photos.clear();
      await dependencies.pin.clear();
      await dependencies.database.reset();
      pinEnabled = false;
      await load();
      platformMessage = 'All local Waymark data was deleted.';
      notifyListeners();
      return true;
    } on Object catch (error) {
      debugPrint('Local data reset was incomplete: $error');
      platformMessage =
          'Some local data could not be deleted. Please try again.';
      notifyListeners();
      return false;
    }
  }
}
