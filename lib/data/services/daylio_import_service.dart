import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../app/constants.dart';
import '../database/app_database.dart';
import 'daylio_parser.dart';

class DaylioImportSummary {
  const DaylioImportSummary({
    required this.imported,
    required this.skipped,
    required this.newOptionsCreated,
    required this.newGroupsCreated,
  });

  final int imported;
  final int skipped;
  final int newOptionsCreated;
  final int newGroupsCreated;
}

class DaylioImportService {
  DaylioImportService(
    this._appDatabase, {
    String Function(String prefix)? createId,
  }) : _createId = createId ?? ((prefix) => '$prefix-${const Uuid().v4()}');

  final AppDatabase _appDatabase;
  final String Function(String prefix) _createId;

  Future<DaylioImportSummary> importCsv(String source) =>
      importRows(parseDaylioCsv(source));

  Future<DaylioImportSummary> importRows(List<DaylioRow> rows) async {
    var imported = 0;
    var skipped = 0;
    var newOptionsCreated = 0;
    var newGroupsCreated = 0;
    await _appDatabase.database.transaction((txn) async {
      var groupRows = await txn.query('groups', orderBy: 'sort_order, name');
      var optionRows = await txn.query(
        'group_options',
        orderBy: 'sort_order, name',
      );
      var activitiesGroup = groupRows
          .where(
            (group) =>
                group['type'] == 'category' &&
                (group['name']! as String).toLowerCase() == 'activities',
          )
          .firstOrNull;
      if (activitiesGroup == null) {
        final now = DateTime.now().toUtc().toIso8601String();
        final id = _createId('grp');
        await txn.insert('groups', {
          'id': id,
          'name': 'Activities',
          'color': '#94a3b8',
          'icon': 'Tag',
          'sort_order': groupRows.length,
          'type': 'category',
          'created_at': now,
        });
        activitiesGroup = (await txn.query(
          'groups',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        )).single;
        newGroupsCreated++;
      }

      final optionByName = {
        for (final option in optionRows)
          (option['name']! as String).toLowerCase(): option['id']! as String,
      };
      final missingActivities = <String, String>{};
      for (final row in rows) {
        for (final activity in row.activities) {
          final key = activity.toLowerCase();
          if (!optionByName.containsKey(key)) {
            missingActivities.putIfAbsent(key, () => activity);
          }
        }
      }
      for (final entry in missingActivities.entries) {
        final id = _createId('option');
        await txn.insert('group_options', {
          'id': id,
          'group_id': activitiesGroup['id'],
          'name': entry.value,
          'icon': 'Tag',
          'sort_order': optionRows
              .where((option) => option['group_id'] == activitiesGroup!['id'])
              .length,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
        optionByName[entry.key] = id;
        newOptionsCreated++;
      }

      final sliderByName = {
        for (final group in groupRows.where(
          (group) => group['type'] == 'slider',
        ))
          (group['name']! as String).toLowerCase(): group,
      };
      final missingScales = <String, (String, int)>{};
      for (final row in rows) {
        for (final scale in row.scales) {
          final key = scale.name.toLowerCase();
          if (!sliderByName.containsKey(key)) {
            final current = missingScales[key];
            missingScales[key] = (
              scale.name,
              current == null || scale.max > current.$2
                  ? scale.max
                  : current.$2,
            );
          }
        }
      }
      for (final entry in missingScales.entries) {
        final id = _createId('grp');
        final max = entry.value.$2 < 2 ? 2 : entry.value.$2;
        final group = <String, Object?>{
          'id': id,
          'name': entry.value.$1,
          'icon': 'BarChart2',
          'sort_order': groupRows.length + newGroupsCreated,
          'type': 'slider',
          'slider_min': 1,
          'slider_max': max,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        };
        await txn.insert('groups', group);
        sliderByName[entry.key] = group;
        newGroupsCreated++;
      }

      groupRows = await txn.query('groups', orderBy: 'sort_order, name');
      optionRows = await txn.query('group_options');
      optionByName
        ..clear()
        ..addEntries(
          optionRows.map(
            (option) => MapEntry(
              (option['name']! as String).toLowerCase(),
              option['id']! as String,
            ),
          ),
        );
      sliderByName
        ..clear()
        ..addEntries(
          groupRows
              .where((group) => group['type'] == 'slider')
              .map(
                (group) =>
                    MapEntry((group['name']! as String).toLowerCase(), group),
              ),
        );

      for (final row in rows) {
        final occurredAt = row.occurredAt.toIso8601String();
        final minute = occurredAt.substring(0, 16);
        final exactDuplicate =
            Sqflite.firstIntValue(
              await txn.rawQuery(
                '''
                SELECT COUNT(*)
                FROM mood_entries e
                LEFT JOIN entry_mood_logs l ON l.entry_id = e.id
                WHERE e.date_key = ? AND e.deleted_at IS NULL
                  AND (substr(e.occurred_at, 1, 16) = ?
                    OR substr(l.logged_at, 1, 16) = ?)
                ''',
                [row.dateKey, minute, minute],
              ),
            ) !=
            0;
        if (exactDuplicate) {
          skipped++;
          continue;
        }
        final existing = (await txn.query(
          'mood_entries',
          where: 'date_key = ? AND deleted_at IS NULL',
          whereArgs: [row.dateKey],
          limit: 1,
        )).firstOrNull;
        final content = row.note.trim();
        if (existing != null &&
            content.isNotEmpty &&
            (existing['content']! as String).contains(content)) {
          skipped++;
          continue;
        }
        final now = DateTime.now().toUtc().toIso8601String();
        final entryId = existing?['id'] as String? ?? _createId('entry');
        if (existing == null) {
          await txn.insert('mood_entries', {
            'id': entryId,
            'title': row.noteTitle.trim().isEmpty ? null : row.noteTitle.trim(),
            'mood_score': row.mood,
            'mood_label': row.mood == null
                ? null
                : moods.firstWhere((mood) => mood.score == row.mood).label,
            'content': content,
            'date_key': row.dateKey,
            'occurred_at': occurredAt,
            'is_important': 0,
            'created_at': now,
            'updated_at': now,
          });
        } else {
          await txn.update(
            'mood_entries',
            {
              if (row.mood != null) 'mood_score': row.mood,
              if (row.mood != null)
                'mood_label': moods
                    .firstWhere((mood) => mood.score == row.mood)
                    .label,
              if (existing['title'] == null && row.noteTitle.trim().isNotEmpty)
                'title': row.noteTitle.trim(),
              'content': _mergeContent(
                existing['content']! as String,
                content,
                occurredAt,
              ),
              'updated_at': now,
            },
            where: 'id = ?',
            whereArgs: [entryId],
          );
        }
        if (row.mood != null) {
          await txn.insert('entry_mood_logs', {
            'id': _createId('log'),
            'entry_id': entryId,
            'mood_score': row.mood,
            'logged_at': occurredAt,
          });
        }
        for (final activity in row.activities) {
          final optionId = optionByName[activity.toLowerCase()];
          if (optionId == null) continue;
          await txn.insert('entry_selections', {
            'entry_id': entryId,
            'option_id': optionId,
            'created_at': now,
            'source': 'import',
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        for (final scale in row.scales) {
          final group = sliderByName[scale.name.toLowerCase()];
          if (group == null) continue;
          final min = group['slider_min']! as int;
          final max = group['slider_max']! as int;
          final scaled = scale.max == max
              ? scale.value
              : ((scale.value / scale.max) * (max - min) + min).round();
          await txn.insert('entry_slider_values', {
            'id': _createId('slider'),
            'entry_id': entryId,
            'group_id': group['id'],
            'value': scaled.clamp(min, max),
            'notes': scale.label,
            'created_at': now,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        imported++;
      }
    });
    return DaylioImportSummary(
      imported: imported,
      skipped: skipped,
      newOptionsCreated: newOptionsCreated,
      newGroupsCreated: newGroupsCreated,
    );
  }
}

String _mergeContent(String existing, String incoming, String occurredAt) {
  final previous = existing.trim();
  final next = incoming.trim();
  if (previous.isEmpty) return next;
  if (next.isEmpty || previous == next || previous.contains(next)) {
    return previous;
  }
  final time = DateTime.parse(occurredAt);
  final label =
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';
  return '$previous\n\n---\n\n### $label\n\n$next';
}
