import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/models.dart';
import '../database/app_database.dart';
import '../database/date_utils.dart';

class AnalyticsOverview {
  const AnalyticsOverview({
    required this.totalEntries,
    required this.moodDays,
    required this.checkIns,
    required this.averageMood,
    required this.bestMood,
    required this.currentStreak,
  });

  final int totalEntries;
  final int moodDays;
  final int checkIns;
  final double averageMood;
  final int bestMood;
  final int currentStreak;
}

class TrendPoint {
  const TrendPoint(this.date, this.mood, this.checkIns);
  final String date;
  final double? mood;
  final int checkIns;
}

class MonthlySummary {
  const MonthlySummary(this.month, this.entryCount, this.averageMood);
  final String month;
  final int entryCount;
  final double? averageMood;
}

class FactorInsight {
  const FactorInsight({
    required this.id,
    required this.name,
    required this.count,
    required this.averageMood,
    required this.delta,
  });
  final String id;
  final String name;
  final int count;
  final double averageMood;
  final double delta;

  String get confidence => count >= 14
      ? 'consistent pattern'
      : count >= 5
      ? 'some signal'
      : 'early signal';
}

class WeeklyDigestDay {
  const WeeklyDigestDay(this.date, this.mood);
  final String date;
  final int mood;
}

class WeeklyDigest {
  const WeeklyDigest({
    this.bestDay,
    this.hardestDay,
    this.topActivities = const [],
    this.trendComparison,
    this.emergingPattern,
  });

  final WeeklyDigestDay? bestDay;
  final WeeklyDigestDay? hardestDay;
  final List<FactorInsight> topActivities;
  final String? trendComparison;
  final FactorInsight? emergingPattern;

  bool get isEmpty =>
      bestDay == null &&
      hardestDay == null &&
      topActivities.isEmpty &&
      trendComparison == null &&
      emergingPattern == null;
}

class CalendarMood {
  const CalendarMood(this.date, this.mood);
  final String date;
  final int mood;
}

class AnalyticsRepository {
  AnalyticsRepository(this._appDatabase);
  final AppDatabase _appDatabase;
  Database get _db => _appDatabase.database;

  Future<AnalyticsOverview> overview({int? days, String? today}) async {
    final current = today ?? todayKey();
    final start = days == null ? null : addDays(current, -days + 1);
    final entries = await _entries(start: start, end: current);
    final moodEntries = entries
        .where((row) => row['mood_score'] != null)
        .toList();
    final average = _average(
      moodEntries.map((row) => row['mood_score']! as int),
    );
    final logs = await _logsForEntries(entries);
    return AnalyticsOverview(
      totalEntries: entries.length,
      moodDays: moodEntries.length,
      checkIns: logs.length,
      averageMood: average,
      bestMood: moodEntries.fold<int>(
        0,
        (best, row) => max(best, row['mood_score']! as int),
      ),
      currentStreak: calculateStreak(
        entries.map((row) => row['date_key']! as String),
        today: current,
      ),
    );
  }

  Future<MoodSummary> summary({int? days, String? today}) async {
    final data = await overview(days: days, today: today);
    return MoodSummary(
      totalEntries: data.totalEntries,
      averageMood: data.averageMood,
      bestMood: data.bestMood,
      currentStreak: data.currentStreak,
    );
  }

  Future<List<MonthlySummary>> monthlySummaries({
    int? days,
    String? today,
  }) async {
    final current = today ?? todayKey();
    final start = days == null ? null : addDays(current, -days + 1);
    final rows = await _db.rawQuery(
      '''
      SELECT substr(date_key, 1, 7) AS month,
             COUNT(*) AS entry_count,
             AVG(mood_score) AS average_mood
      FROM mood_entries
      WHERE deleted_at IS NULL AND date_key <= ?
        ${start == null ? '' : 'AND date_key >= ?'}
      GROUP BY month
      ORDER BY month DESC
      ''',
      [current, ?start],
    );
    return [
      for (final row in rows)
        MonthlySummary(
          row['month']! as String,
          row['entry_count']! as int,
          (row['average_mood'] as num?)?.toDouble(),
        ),
    ];
  }

  Future<Map<int, int>> moodDistribution({int? days, String? today}) async {
    final current = today ?? todayKey();
    final entries = await _entries(
      start: days == null ? null : addDays(current, -days + 1),
      end: current,
    );
    final result = {for (var score = 1; score <= 5; score++) score: 0};
    for (final entry in entries) {
      final score = entry['mood_score'] as int?;
      if (score != null) result[score] = result[score]! + 1;
    }
    return result;
  }

  Future<List<TrendPoint>> moodTrend({int? days = 14, String? today}) async {
    final current = today ?? todayKey();
    final start = days == null ? null : addDays(current, -days + 1);
    final entries = await _entries(start: start, end: current);
    final logs = await _logsForEntries(entries);
    final byDate = <String, List<int>>{};
    final entryDates = {
      for (final row in entries)
        row['id']! as String: row['date_key']! as String,
    };
    for (final log in logs) {
      final date = entryDates[log['entry_id']];
      if (date != null) (byDate[date] ??= []).add(log['mood_score']! as int);
    }
    for (final entry in entries) {
      final date = entry['date_key']! as String;
      final score = entry['mood_score'] as int?;
      if (score != null && (byDate[date]?.isEmpty ?? true)) {
        (byDate[date] ??= []).add(score);
      }
    }
    final dates = <String>[];
    if (days == null) {
      dates.addAll(byDate.keys);
      dates.sort();
    } else {
      for (
        var date = start!;
        date.compareTo(current) <= 0;
        date = addDays(date, 1)
      ) {
        dates.add(date);
      }
    }
    return dates.map((date) {
      final values = byDate[date] ?? const <int>[];
      return TrendPoint(
        date,
        values.isEmpty ? null : _average(values),
        values.length,
      );
    }).toList();
  }

  Future<List<FactorInsight>> factorInsights({int? days, String? today}) async {
    final current = today ?? todayKey();
    final start = days == null ? null : addDays(current, -days + 1);
    final dateFilter = start == null
        ? 'date_key <= ?'
        : 'date_key BETWEEN ? AND ?';
    final args = start == null ? <Object?>[current] : <Object?>[start, current];
    final rows = await _db.rawQuery('''
      WITH filtered_entries AS (
        SELECT id, mood_score FROM mood_entries
        WHERE deleted_at IS NULL AND mood_score IS NOT NULL AND $dateFilter
      ), overall AS (
        SELECT COALESCE(AVG(mood_score), 0) AS average_mood
        FROM filtered_entries
      )
      SELECT o.id, o.name, COUNT(DISTINCT e.id) AS count,
             AVG(e.mood_score) AS average_mood,
             overall.average_mood AS overall_average
      FROM entry_selections s JOIN group_options o ON o.id = s.option_id
      JOIN filtered_entries e ON e.id = s.entry_id
      CROSS JOIN overall
      GROUP BY o.id, o.name, overall.average_mood
      HAVING COUNT(DISTINCT e.id) >= 1
      ORDER BY count DESC, o.name
    ''', args);
    return rows
        .map(
          (row) => FactorInsight(
            id: row['id']! as String,
            name: row['name']! as String,
            count: row['count']! as int,
            averageMood: (row['average_mood']! as num).toDouble(),
            delta:
                (row['average_mood']! as num).toDouble() -
                (row['overall_average']! as num).toDouble(),
          ),
        )
        .toList();
  }

  Future<List<FactorInsight>> activityAssociations({
    int? days,
    String? today,
  }) async {
    final factors = await factorInsights(days: days, today: today);
    return factors.where((factor) => factor.count >= 5).toList();
  }

  Future<WeeklyDigest> weeklyDigest({String? today}) async {
    final current = today ?? todayKey();
    final thisWeek = (await _entries(
      start: addDays(current, -6),
      end: current,
    )).where((entry) => entry['mood_score'] != null).toList();
    final lastWeek = (await _entries(
      start: addDays(current, -13),
      end: addDays(current, -7),
    )).where((entry) => entry['mood_score'] != null).toList();
    final ranked = [...thisWeek]
      ..sort(
        (a, b) => (a['mood_score']! as int).compareTo(b['mood_score']! as int),
      );
    final activities = await factorInsights(days: 7, today: current);
    final associations = await activityAssociations(today: current)
      ..sort((a, b) => b.count.compareTo(a.count));
    final comparison = thisWeek.length < 3 || lastWeek.isEmpty
        ? null
        : _weekComparison(
            _average(thisWeek.map((entry) => entry['mood_score']! as int)),
            _average(lastWeek.map((entry) => entry['mood_score']! as int)),
          );
    final best = ranked.lastOrNull;
    final hardest = ranked.length > 1 ? ranked.first : null;
    return WeeklyDigest(
      bestDay: best == null
          ? null
          : WeeklyDigestDay(
              best['date_key']! as String,
              best['mood_score']! as int,
            ),
      hardestDay: hardest == null
          ? null
          : WeeklyDigestDay(
              hardest['date_key']! as String,
              hardest['mood_score']! as int,
            ),
      topActivities: activities.take(3).toList(),
      trendComparison: comparison,
      emergingPattern: associations.firstOrNull,
    );
  }

  Future<List<CalendarMood>> calendarMonth({String? today}) async {
    final current = DateTime.parse(today ?? todayKey());
    final first = DateTime(current.year, current.month);
    final last = DateTime(current.year, current.month + 1, 0);
    final start = dateKey(first.subtract(Duration(days: first.weekday % 7)));
    final end = dateKey(last.add(Duration(days: 6 - (last.weekday % 7))));
    final entries = await _entries(start: start, end: end);
    return [
      for (final entry in entries)
        if (entry['mood_score'] case final int mood)
          CalendarMood(entry['date_key']! as String, mood),
    ];
  }

  Future<List<Map<String, Object?>>> _entries({String? start, String? end}) {
    final where = ['deleted_at IS NULL'];
    final args = <Object?>[];
    if (start != null) {
      where.add('date_key >= ?');
      args.add(start);
    }
    if (end != null) {
      where.add('date_key <= ?');
      args.add(end);
    }
    return _db.query(
      'mood_entries',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'date_key',
    );
  }

  Future<List<Map<String, Object?>>> _logsForEntries(
    List<Map<String, Object?>> entries,
  ) {
    if (entries.isEmpty) return Future.value([]);
    final ids = entries.map((row) => row['id']).toList();
    return _db.query(
      'entry_mood_logs',
      where: 'entry_id IN (${List.filled(ids.length, '?').join(',')})',
      whereArgs: ids,
    );
  }
}

List<double?> movingAverage(List<TrendPoint> points, {int window = 7}) {
  return [
    for (var index = 0; index < points.length; index++)
      _averageNullable(
        points
            .sublist(max(0, index - window + 1), index + 1)
            .map((point) => point.mood)
            .whereType<double>(),
      ),
  ];
}

String _weekComparison(double current, double previous) {
  final delta = current - previous;
  if (delta.abs() < .3) return 'about the same as last week';
  return delta > 0
      ? 'a bit higher than last week'
      : 'a bit lower than last week';
}

double? _averageNullable(Iterable<double> values) {
  final list = values.toList();
  return list.isEmpty ? null : list.reduce((a, b) => a + b) / list.length;
}

double _average(Iterable<int> values) {
  final list = values.toList();
  return list.isEmpty ? 0 : list.reduce((a, b) => a + b) / list.length;
}
