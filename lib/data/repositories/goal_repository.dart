import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/models.dart';
import '../database/app_database.dart';
import '../database/date_utils.dart';

class GoalRepository {
  GoalRepository(this._appDatabase, {String Function(String prefix)? createId})
    : _createId = createId ?? ((prefix) => '$prefix-${const Uuid().v4()}');

  final AppDatabase _appDatabase;
  final String Function(String prefix) _createId;
  Database get _db => _appDatabase.database;

  Future<String> save({
    String? id,
    required String title,
    String? description,
    required int frequencyPerWeek,
    List<String> activityOptionIds = const [],
  }) async {
    if (title.trim().isEmpty) throw ArgumentError('Goal title is required.');
    if (frequencyPerWeek < 1 || frequencyPerWeek > 7) {
      throw ArgumentError.value(frequencyPerWeek, 'frequencyPerWeek');
    }
    final goalId = id ?? _createId('goal');
    final existing = id == null
        ? null
        : (await _db.query(
            'goals',
            where: 'id = ?',
            whereArgs: [id],
            limit: 1,
          )).firstOrNull;
    final now = DateTime.now().toUtc().toIso8601String();
    await _db.transaction((txn) async {
      final row = {
        'id': goalId,
        'title': title.trim(),
        'description': description?.trim(),
        'frequency_per_week': frequencyPerWeek,
        'created_at': existing?['created_at'] ?? now,
        'updated_at': now,
      };
      if (existing == null) {
        await txn.insert('goals', row);
      } else {
        await txn.update('goals', row, where: 'id = ?', whereArgs: [goalId]);
      }
      await txn.delete(
        'goal_activity_links',
        where: 'goal_id = ?',
        whereArgs: [goalId],
      );
      for (final optionId in activityOptionIds.toSet()) {
        await txn.insert('goal_activity_links', {
          'id': _createId('goal-link'),
          'goal_id': goalId,
          'option_id': optionId,
          'created_at': now,
        });
      }
    });
    return goalId;
  }

  Future<List<Goal>> list({String? today}) async {
    final current = today ?? todayKey();
    final weekStart = mondayOfWeek(current);
    final rows = await _db.query('goals', orderBy: 'created_at DESC');
    final options = {
      for (final row in await _db.query('group_options'))
        row['id']! as String: row['name']! as String,
    };
    final result = <Goal>[];
    for (final row in rows) {
      final id = row['id']! as String;
      final dates = await effectiveDates(id);
      final links = await _db.query(
        'goal_activity_links',
        where: 'goal_id = ?',
        whereArgs: [id],
        orderBy: 'created_at',
      );
      final optionIds = links
          .map((link) => link['option_id']! as String)
          .toList();
      final thisWeek =
          dates
              .where(
                (date) =>
                    date.compareTo(weekStart) >= 0 &&
                    date.compareTo(current) <= 0,
              )
              .toList()
            ..sort();
      result.add(
        Goal(
          id: id,
          title: row['title']! as String,
          description: row['description'] as String?,
          frequencyPerWeek: row['frequency_per_week']! as int,
          streak: calculateStreak(dates, today: current),
          createdAt: DateTime.parse(row['created_at']! as String),
          updatedAt: DateTime.parse(row['updated_at']! as String),
          alreadyCompletedToday: dates.contains(current),
          completionsThisWeek: thisWeek.length,
          activityOptionIds: optionIds,
          activityOptionNames: optionIds
              .map((id) => options[id])
              .whereType<String>()
              .toList(),
        ),
      );
    }
    return result;
  }

  Future<void> toggle(String goalId, {String? date}) async {
    final links =
        Sqflite.firstIntValue(
          await _db.rawQuery(
            'SELECT COUNT(*) FROM goal_activity_links WHERE goal_id = ?',
            [goalId],
          ),
        ) ??
        0;
    if (links > 0) return;
    final key = date ?? todayKey();
    final existing = (await _db.query(
      'goal_completions',
      where: 'goal_id = ? AND date_key = ?',
      whereArgs: [goalId, key],
      limit: 1,
    )).firstOrNull;
    if (existing == null) {
      await _db.insert('goal_completions', {
        'id': _createId('completion'),
        'goal_id': goalId,
        'date_key': key,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    } else {
      await _db.delete(
        'goal_completions',
        where: 'id = ?',
        whereArgs: [existing['id']],
      );
    }
  }

  Future<List<String>> effectiveDates(String goalId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT date_key FROM goal_completions WHERE goal_id = ?
      UNION
      SELECT e.date_key
      FROM goal_activity_links l
      JOIN entry_selections s ON s.option_id = l.option_id
      JOIN mood_entries e ON e.id = s.entry_id AND e.deleted_at IS NULL
      WHERE l.goal_id = ?
      ORDER BY date_key DESC
    ''',
      [goalId, goalId],
    );
    return rows.map((row) => row['date_key']! as String).toList();
  }

  Future<void> delete(String goalId) =>
      _db.delete('goals', where: 'id = ?', whereArgs: [goalId]);
}
