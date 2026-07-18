import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';

const _bioPreferenceKeys = {'bio_name', 'bio_date_of_birth', 'bio_gender'};
const _deviceEnablePreferenceKeys = {
  'reminder_enabled',
  'health_enabled',
  'weather_enabled',
};

class BackupImportSummary {
  const BackupImportSummary({
    required this.imported,
    required this.merged,
    required this.skipped,
  });

  final int imported;
  final int merged;
  final int skipped;
}

class BackupRepository {
  BackupRepository(
    this._appDatabase, {
    String Function(String prefix)? createId,
  }) : _createId = createId ?? ((prefix) => '$prefix-${const Uuid().v4()}');

  final AppDatabase _appDatabase;
  final String Function(String prefix) _createId;
  Database get _db => _appDatabase.database;

  Future<Map<String, Object?>> export() async {
    final entries = await _db.query(
      'mood_entries',
      where: 'deleted_at IS NULL',
      orderBy: 'date_key DESC',
    );
    final groups = await _db.query('groups', orderBy: 'sort_order');
    final groupOptions = _rowsBy(
      await _db.query('group_options', orderBy: 'group_id, sort_order'),
      'group_id',
    );
    final relations = await _exportRelations();
    final preferences = await _db.query('preferences');
    final preferenceValues = {
      for (final row in preferences)
        row['key']! as String: row['value']! as String,
    };
    return {
      'version': 3,
      'configurationMode': 'replaceWhenEmpty',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'entries': [for (final entry in entries) _exportEntry(entry, relations)],
      'groups': [
        for (final group in groups)
          {
            ...group,
            'slider_labels': _labels(group['slider_labels']),
            'options': groupOptions[group['id']] ?? const [],
          },
      ],
      'tags': await _db.query('tags'),
      'bio': {
        'name': _bioText(preferenceValues['bio_name']),
        'dateOfBirth': _validBirthDate(preferenceValues['bio_date_of_birth']),
        'gender': _bioText(preferenceValues['bio_gender']),
      },
      'preferences': [
        for (final row in preferences)
          if (!_bioPreferenceKeys.contains(row['key'])) row,
      ],
      'goals': await _db.query('goals'),
      'goalCompletions': await _db.query('goal_completions'),
      'goalActivityLinks': await _db.query('goal_activity_links'),
      'prompts': await _db.query('prompts'),
    };
  }

  Future<
    ({
      Map<String, List<Map<String, Object?>>> logs,
      Map<String, List<Map<String, Object?>>> tags,
      Map<String, List<Map<String, Object?>>> selections,
      Map<String, List<Map<String, Object?>>> sliders,
      Map<String, List<Map<String, Object?>>> answers,
      Map<String, List<Map<String, Object?>>> photos,
    })
  >
  _exportRelations() async {
    final logs = await _db.rawQuery(
      'SELECT l.* FROM entry_mood_logs l JOIN mood_entries e ON e.id = l.entry_id WHERE e.deleted_at IS NULL ORDER BY l.entry_id, l.logged_at',
    );
    final tags = await _db.rawQuery(
      'SELECT et.entry_id AS _entry_id, t.* FROM tags t JOIN entry_tags et ON et.tag_id = t.id JOIN mood_entries e ON e.id = et.entry_id WHERE e.deleted_at IS NULL',
    );
    final selections = await _db.rawQuery(
      'SELECT s.entry_id AS _entry_id, o.*, g.name AS group_name, g.color AS group_color, g.icon AS group_icon, s.option_id, s.created_at AS selection_created_at, s.source AS selection_source FROM group_options o JOIN groups g ON g.id = o.group_id JOIN entry_selections s ON s.option_id = o.id JOIN mood_entries e ON e.id = s.entry_id WHERE e.deleted_at IS NULL',
    );
    final sliders = await _db.rawQuery(
      'SELECT v.*, g.name AS group_name, g.color AS group_color, g.icon AS group_icon, g.slider_min, g.slider_max, g.slider_labels FROM entry_slider_values v JOIN groups g ON g.id = v.group_id JOIN mood_entries e ON e.id = v.entry_id WHERE e.deleted_at IS NULL',
    );
    final answers = await _db.rawQuery(
      'SELECT a.entry_id AS _entry_id, a.id, a.prompt_id, p.question, p.color, p.icon, a.answer, a.created_at FROM entry_prompt_answers a JOIN prompts p ON p.id = a.prompt_id JOIN mood_entries e ON e.id = a.entry_id WHERE e.deleted_at IS NULL',
    );
    final photos = await _db.rawQuery(
      'SELECT p.* FROM entry_photos p JOIN mood_entries e ON e.id = p.entry_id WHERE e.deleted_at IS NULL ORDER BY p.entry_id, p.sort_order',
    );
    return (
      logs: _rowsBy(logs, 'entry_id'),
      tags: _rowsBy(tags, '_entry_id', removeKey: true),
      selections: _rowsBy(selections, '_entry_id', removeKey: true),
      sliders: _rowsBy(sliders, 'entry_id'),
      answers: _rowsBy(answers, '_entry_id', removeKey: true),
      photos: _rowsBy(photos, 'entry_id'),
    );
  }

  Map<String, Object?> _exportEntry(
    Map<String, Object?> entry,
    ({
      Map<String, List<Map<String, Object?>>> logs,
      Map<String, List<Map<String, Object?>>> tags,
      Map<String, List<Map<String, Object?>>> selections,
      Map<String, List<Map<String, Object?>>> sliders,
      Map<String, List<Map<String, Object?>>> answers,
      Map<String, List<Map<String, Object?>>> photos,
    })
    relations,
  ) {
    final id = entry['id']! as String;
    final logs = relations.logs[id] ?? const [];
    final scores = logs.map((row) => row['mood_score']! as int).toList();
    return {
      ...entry,
      'energy': null,
      'stress': null,
      'note': entry['content'],
      'is_important': entry['is_important'] == 1,
      'tags': relations.tags[id] ?? const [],
      'selections': relations.selections[id] ?? const [],
      'slider_values': relations.sliders[id] ?? const [],
      'mood_logs': logs,
      'mood_stats': {
        'latestMood': scores.isEmpty ? entry['mood_score'] : scores.last,
        'averageMood': scores.isEmpty
            ? entry['mood_score']
            : scores.reduce((a, b) => a + b) / scores.length,
        'minMood': scores.isEmpty
            ? entry['mood_score']
            : scores.reduce((a, b) => a < b ? a : b),
        'maxMood': scores.isEmpty
            ? entry['mood_score']
            : scores.reduce((a, b) => a > b ? a : b),
        'checkInCount': scores.length,
        'volatility': scores.length < 2 ? 'steady' : null,
      },
      'prompt_answers': relations.answers[id] ?? const [],
      'photos': relations.photos[id] ?? const [],
    };
  }

  Future<Set<String>> photoPathsForArchiveImport(
    Map<String, Object?> backup,
  ) async {
    final entries = _mapList(backup['entries'], 'entries', required: true);
    return _db.transaction((txn) async {
      await _validateImportEntries(txn, entries);
      final accepted = <String>{};
      for (final entry in entries) {
        final id = _requiredString(entry['id'], 'Entry id');
        final matchingEntries = await txn.query(
          'mood_entries',
          columns: ['deleted_at'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (matchingEntries.isNotEmpty &&
            matchingEntries.single['deleted_at'] == null) {
          continue;
        }
        final restoringTombstone = matchingEntries.isNotEmpty;
        for (final photo in _mapList(entry['photos'], 'entry photos')) {
          final relativePath = _requiredString(
            photo['relative_path'],
            'Photo path',
          );
          accepted.add(relativePath);
          final photoId = _optionalString(photo['id']);
          final conflicts = await txn.query(
            'entry_photos',
            columns: ['entry_id', 'relative_path'],
            where: photoId == null
                ? 'relative_path = ?'
                : 'id = ? OR relative_path = ?',
            whereArgs: photoId == null
                ? [relativePath]
                : [photoId, relativePath],
          );
          if (conflicts.any(
            (row) => !restoringTombstone || row['entry_id'] != id,
          )) {
            throw const FormatException(
              'Backup photo conflicts with existing local data.',
            );
          }
        }
      }
      return accepted;
    });
  }

  Future<BackupImportSummary> import(Map<String, Object?> backup) async {
    final version = backup['version'];
    final entries = _mapList(backup['entries'], 'entries', required: true);
    if (version != 1 && version != 2 && version != 3) {
      throw const FormatException('Unsupported Waymark backup.');
    }
    final bio = version == 3 ? _importBio(backup['bio']) : null;
    final preferences = [
      for (final row in _mapList(backup['preferences'], 'preferences'))
        if (!_bioPreferenceKeys.contains(row['key'])) _portablePreference(row),
    ];
    for (final key in _deviceEnablePreferenceKeys) {
      if (!preferences.any((row) => row['key'] == key)) {
        preferences.add({
          'key': key,
          'value': 'false',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    }

    var imported = 0;
    var merged = 0;
    var skipped = 0;
    await _db.transaction((txn) async {
      final localEntryCount = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT COUNT(*) FROM mood_entries'),
      );
      final localGoalCount = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT COUNT(*) FROM goals'),
      );
      final replaceConfiguration =
          backup['configurationMode'] == 'replaceWhenEmpty' &&
          localEntryCount == 0 &&
          localGoalCount == 0;
      if (replaceConfiguration) {
        await txn.delete('prompts');
        await txn.delete('groups');
      }
      for (final group in _mapList(backup['groups'], 'groups')) {
        final row = {...group};
        final options = _mapList(row.remove('options'), 'group options');
        if (row['slider_labels'] is List) {
          row['slider_labels'] = jsonEncode(row['slider_labels']);
        }
        await _upsertById(txn, 'groups', row);
        for (final option in options) {
          await _upsertById(txn, 'group_options', option);
        }
      }
      await _insertAll(txn, 'tags', backup['tags']);
      await _insertAll(txn, 'preferences', preferences, replace: true);
      if (bio != null) {
        final updatedAt = DateTime.now().toUtc().toIso8601String();
        for (final entry in bio.entries) {
          await txn.insert('preferences', {
            'key': entry.key,
            'value': entry.value,
            'updated_at': updatedAt,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      for (final prompt in _mapList(backup['prompts'], 'prompts')) {
        await _upsertById(txn, 'prompts', prompt);
      }
      for (final goal in _mapList(backup['goals'], 'goals')) {
        final row = {...goal}
          ..remove('completed')
          ..remove('streak')
          ..remove('period_start')
          ..remove('last_completed_date');
        await txn.insert(
          'goals',
          row,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      for (final completion in _mapList(
        backup['goalCompletions'],
        'goal completions',
      )) {
        if (await _exists(txn, 'goals', completion['goal_id'])) {
          await txn.insert(
            'goal_completions',
            completion,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
      for (final link in _mapList(
        backup['goalActivityLinks'],
        'goal activity links',
      )) {
        if (await _exists(txn, 'goals', link['goal_id']) &&
            await _exists(txn, 'group_options', link['option_id'])) {
          await txn.insert(
            'goal_activity_links',
            link,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
      await _validateImportEntries(txn, entries);
      for (final entry in entries) {
        switch (await _importEntry(txn, entry)) {
          case _ImportResult.imported:
            imported++;
          case _ImportResult.merged:
            merged++;
          case _ImportResult.skipped:
            skipped++;
        }
      }
    });
    return BackupImportSummary(
      imported: imported,
      merged: merged,
      skipped: skipped,
    );
  }

  Future<_ImportResult> _importEntry(
    Transaction txn,
    Map<String, Object?> source,
  ) async {
    final entry = {...source};
    final tags = _mapList(entry.remove('tags'), 'entry tags');
    final selections = _mapList(entry.remove('selections'), 'entry selections');
    final sliders = _mapList(entry.remove('slider_values'), 'entry sliders');
    final logs = _mapList(entry.remove('mood_logs'), 'entry mood logs');
    final answers = _mapList(
      entry.remove('prompt_answers'),
      'entry prompt answers',
    );
    final photos = _mapList(entry.remove('photos'), 'entry photos');
    entry
      ..remove('mood_stats')
      ..remove('energy')
      ..remove('stress');

    final id = _requiredString(entry['id'], 'Entry id');
    final now = DateTime.now().toUtc().toIso8601String();
    final occurredAt = _dateTimeString(entry['occurred_at']) ?? now;
    final dateKey = _dateKey(entry['date_key'], occurredAt);
    final mood = entry['mood_score'];
    if (mood != null && (mood is! int || mood < 1 || mood > 5)) {
      throw const FormatException('Entry mood score is invalid.');
    }
    final healthSteps = _optionalNonNegativeInt(
      entry['health_steps'],
      'Entry health steps',
    );
    final healthActiveCalories = _optionalNonNegativeNumber(
      entry['health_active_calories'],
      'Entry health active calories',
    );
    final healthDistanceMeters = _optionalNonNegativeNumber(
      entry['health_distance_meters'],
      'Entry health distance',
    );
    final healthWorkouts = _optionalNonNegativeInt(
      entry['health_workouts'],
      'Entry health workouts',
    );
    final matchingRows = await txn.query(
      'mood_entries',
      columns: ['deleted_at'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (matchingRows.isNotEmpty) {
      if (matchingRows.single['deleted_at'] == null) {
        return _ImportResult.skipped;
      }
      await txn.delete('mood_entries', where: 'id = ?', whereArgs: [id]);
    }
    final content = (entry['content'] ?? entry['note'] ?? '').toString().trim();
    final existingForDate = (await txn.query(
      'mood_entries',
      where: 'date_key = ? AND deleted_at IS NULL',
      whereArgs: [dateKey],
      limit: 1,
    )).firstOrNull;
    final targetId = existingForDate?['id'] as String? ?? id;
    final merged = existingForDate != null;

    if (merged) {
      await txn.update(
        'mood_entries',
        {
          'mood_score': ?mood,
          'mood_label': ?_optionalString(entry['mood_label']),
          'content': _mergeContent(
            existingForDate['content']! as String,
            content,
            occurredAt,
          ),
          'is_important':
              _truthy(existingForDate['is_important']) ||
                  _truthy(entry['is_important'])
              ? 1
              : 0,
          'important_reason': _mergeOptionalText(
            existingForDate['important_reason'] as String?,
            entry['important_reason'] as String?,
          ),
          'weather_temp_c':
              entry['weather_temp_c'] ?? existingForDate['weather_temp_c'],
          'weather_code':
              entry['weather_code'] ?? existingForDate['weather_code'],
          'weather_condition':
              _optionalString(entry['weather_condition']) ??
              existingForDate['weather_condition'],
          'health_steps': healthSteps ?? existingForDate['health_steps'],
          'health_active_calories':
              healthActiveCalories ?? existingForDate['health_active_calories'],
          'health_distance_meters':
              healthDistanceMeters ?? existingForDate['health_distance_meters'],
          'health_workouts':
              healthWorkouts ?? existingForDate['health_workouts'],
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [targetId],
      );
    } else {
      await txn.insert('mood_entries', {
        'id': id,
        'title': _optionalString(entry['title']),
        'mood_score': mood,
        'mood_label': _optionalString(entry['mood_label']),
        'content': content,
        'date_key': dateKey,
        'occurred_at': occurredAt,
        'is_important': _truthy(entry['is_important']) ? 1 : 0,
        'important_reason': _optionalString(entry['important_reason']),
        'weather_temp_c': entry['weather_temp_c'],
        'weather_code': entry['weather_code'],
        'weather_condition': _optionalString(entry['weather_condition']),
        'health_steps': healthSteps,
        'health_active_calories': healthActiveCalories,
        'health_distance_meters': healthDistanceMeters,
        'health_workouts': healthWorkouts,
        'created_at': _dateTimeString(entry['created_at']) ?? now,
        'updated_at': _dateTimeString(entry['updated_at']) ?? now,
        'deleted_at': _dateTimeString(entry['deleted_at']),
      });
    }

    for (final tag in tags) {
      await txn.insert(
        'tags',
        tag,
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      final tagId = tag['id'];
      if (await _exists(txn, 'tags', tagId)) {
        await txn.insert('entry_tags', {
          'entry_id': targetId,
          'tag_id': tagId,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    for (final selection in selections) {
      final optionId = selection['id'] ?? selection['option_id'];
      if (await _exists(txn, 'group_options', optionId)) {
        await txn.insert('entry_selections', {
          'entry_id': targetId,
          'option_id': optionId,
          'created_at':
              _dateTimeString(
                selection['selection_created_at'] ?? selection['created_at'],
              ) ??
              now,
          'source':
              _optionalString(
                selection['selection_source'] ?? selection['source'],
              ) ??
              'user',
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    for (final slider in sliders) {
      final groupId = slider['group_id'];
      final groupRows = groupId is String
          ? await txn.query(
              'groups',
              columns: ['slider_min', 'slider_max'],
              where: 'id = ?',
              whereArgs: [groupId],
              limit: 1,
            )
          : const <Map<String, Object?>>[];
      if (groupRows.isEmpty) continue;
      final value = slider['value'];
      final minimum = groupRows.single['slider_min'];
      final maximum = groupRows.single['slider_max'];
      if (value is! int ||
          minimum is! int ||
          maximum is! int ||
          value < minimum ||
          value > maximum) {
        throw const FormatException('Entry slider value is invalid.');
      }
      await txn.insert('entry_slider_values', {
        'id': _optionalString(slider['id']) ?? _createId('slider'),
        'entry_id': targetId,
        'group_id': groupId,
        'value': value,
        'notes': _optionalString(slider['notes']),
        'created_at': _dateTimeString(slider['created_at']) ?? now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    final moodLogs = logs.isEmpty && mood is int
        ? [
            {
              'id': _createId('log'),
              'mood_score': mood,
              'logged_at': occurredAt,
            },
          ]
        : logs;
    for (final log in moodLogs) {
      final score = log['mood_score'];
      if (score is! int || score < 1 || score > 5) continue;
      await txn.insert('entry_mood_logs', {
        'id': _optionalString(log['id']) ?? _createId('log'),
        'entry_id': targetId,
        'mood_score': score,
        'logged_at': _dateTimeString(log['logged_at']) ?? occurredAt,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final answer in answers) {
      final promptId = answer['prompt_id'];
      if (!await _exists(txn, 'prompts', promptId)) continue;
      final text = _optionalString(answer['answer']);
      if (text == null) continue;
      await txn.insert('entry_prompt_answers', {
        'id': _optionalString(answer['id']) ?? _createId('answer'),
        'entry_id': targetId,
        'prompt_id': promptId,
        'answer': text,
        'created_at': _dateTimeString(answer['created_at']) ?? now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (var index = 0; index < photos.length; index++) {
      final photo = photos[index];
      final relativePath = _requiredString(
        photo['relative_path'],
        'Photo path',
      );
      if (!_safeRelativePath(relativePath)) {
        throw const FormatException('Backup contains an unsafe photo path.');
      }
      await txn.insert('entry_photos', {
        'id': _optionalString(photo['id']) ?? _createId('photo'),
        'entry_id': targetId,
        'relative_path': relativePath,
        'mime_type': _optionalString(photo['mime_type']),
        'width': photo['width'],
        'height': photo['height'],
        'file_size': photo['file_size'],
        'sort_order': photo['sort_order'] ?? index,
        'created_at': _dateTimeString(photo['created_at']) ?? now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    return merged ? _ImportResult.merged : _ImportResult.imported;
  }

  Future<void> _validateImportEntries(
    Transaction txn,
    List<Map<String, Object?>> entries,
  ) async {
    final entryIds = <String>{};
    final sliderIds = <String>{};
    final logIds = <String>{};
    final answerIds = <String>{};
    final photoIds = <String>{};
    final photoPaths = <String>{};
    final now = DateTime.now().toUtc().toIso8601String();

    for (final source in entries) {
      final entry = {...source};
      final tags = _mapList(entry.remove('tags'), 'entry tags');
      final selections = _mapList(
        entry.remove('selections'),
        'entry selections',
      );
      final sliders = _mapList(entry.remove('slider_values'), 'entry sliders');
      final logs = _mapList(entry.remove('mood_logs'), 'entry mood logs');
      final answers = _mapList(
        entry.remove('prompt_answers'),
        'entry prompt answers',
      );
      final photos = _mapList(entry.remove('photos'), 'entry photos');

      final id = _requiredString(entry['id'], 'Entry id');
      if (!entryIds.add(id)) {
        throw const FormatException('Backup contains duplicate entry ids.');
      }
      for (final key in [
        'title',
        'mood_label',
        'content',
        'note',
        'important_reason',
        'weather_condition',
      ]) {
        _validateOptionalStringField(entry, key, 'Entry $key');
      }
      for (final key in [
        'occurred_at',
        'created_at',
        'updated_at',
        'deleted_at',
      ]) {
        _validateOptionalDateTimeField(entry, key, 'Entry $key');
      }
      final occurredAt = _dateTimeString(entry['occurred_at']) ?? now;
      _dateKey(entry['date_key'], occurredAt);
      final mood = entry['mood_score'];
      if (mood != null && (mood is! int || mood < 1 || mood > 5)) {
        throw const FormatException('Entry mood score is invalid.');
      }
      final important = entry['is_important'];
      if (important != null &&
          important is! bool &&
          important != 0 &&
          important != 1) {
        throw const FormatException('Entry importance is invalid.');
      }
      final temperature = entry['weather_temp_c'];
      if (temperature != null &&
          (temperature is! num || !temperature.isFinite)) {
        throw const FormatException('Entry weather temperature is invalid.');
      }
      if (entry['weather_code'] != null && entry['weather_code'] is! int) {
        throw const FormatException('Entry weather code is invalid.');
      }
      _optionalNonNegativeInt(entry['health_steps'], 'Entry health steps');
      _optionalNonNegativeNumber(
        entry['health_active_calories'],
        'Entry health active calories',
      );
      _optionalNonNegativeNumber(
        entry['health_distance_meters'],
        'Entry health distance',
      );
      _optionalNonNegativeInt(
        entry['health_workouts'],
        'Entry health workouts',
      );

      for (final tag in tags) {
        _requiredString(tag['id'], 'Tag id');
        _requiredString(tag['name'], 'Tag name');
        _validateOptionalStringField(tag, 'color', 'Tag color');
        _validateOptionalDateTimeField(tag, 'created_at', 'Tag created_at');
      }
      for (final selection in selections) {
        _requiredString(
          selection['id'] ?? selection['option_id'],
          'Selection option id',
        );
        _validateOptionalStringField(
          selection,
          'selection_source',
          'Selection source',
        );
        _validateOptionalStringField(selection, 'source', 'Selection source');
        _validateOptionalDateTimeField(
          selection,
          'selection_created_at',
          'Selection created_at',
        );
        _validateOptionalDateTimeField(
          selection,
          'created_at',
          'Selection created_at',
        );
      }
      for (final slider in sliders) {
        _validateUniqueOptionalId(slider, sliderIds, 'Slider');
        final groupId = _requiredString(slider['group_id'], 'Slider group id');
        _validateOptionalStringField(slider, 'notes', 'Slider notes');
        _validateOptionalDateTimeField(
          slider,
          'created_at',
          'Slider created_at',
        );
        final value = slider['value'];
        if (value is! int) {
          throw const FormatException('Entry slider value is invalid.');
        }
        final groups = await txn.query(
          'groups',
          columns: ['slider_min', 'slider_max'],
          where: 'id = ?',
          whereArgs: [groupId],
          limit: 1,
        );
        if (groups.isNotEmpty) {
          final minimum = groups.single['slider_min'];
          final maximum = groups.single['slider_max'];
          if (minimum is! int ||
              maximum is! int ||
              value < minimum ||
              value > maximum) {
            throw const FormatException('Entry slider value is invalid.');
          }
        }
      }
      for (final log in logs) {
        _validateUniqueOptionalId(log, logIds, 'Mood log');
        final score = log['mood_score'];
        if (score is! int || score < 1 || score > 5) {
          throw const FormatException('Entry mood log is invalid.');
        }
        _validateOptionalDateTimeField(log, 'logged_at', 'Mood log time');
      }
      for (final answer in answers) {
        _validateUniqueOptionalId(answer, answerIds, 'Prompt answer');
        _requiredString(answer['prompt_id'], 'Prompt answer prompt id');
        if (answer['answer'] is! String) {
          throw const FormatException('Prompt answer text is invalid.');
        }
        _validateOptionalDateTimeField(
          answer,
          'created_at',
          'Prompt answer created_at',
        );
      }
      for (final photo in photos) {
        _validateUniqueOptionalId(photo, photoIds, 'Photo');
        final relativePath = _requiredString(
          photo['relative_path'],
          'Photo path',
        );
        if (!_safeRelativePath(relativePath) || !photoPaths.add(relativePath)) {
          throw const FormatException(
            'Backup contains a conflicting photo path.',
          );
        }
        _validateOptionalStringField(photo, 'mime_type', 'Photo mime type');
        for (final key in ['width', 'height', 'file_size', 'sort_order']) {
          _optionalNonNegativeInt(photo[key], 'Photo $key');
        }
        _validateOptionalDateTimeField(photo, 'created_at', 'Photo created_at');
      }
    }
  }

  Future<void> _upsertById(
    Transaction txn,
    String table,
    Map<String, Object?> row,
  ) async {
    final id = _requiredString(row['id'], '$table id');
    final updated = await txn.update(
      table,
      row,
      where: 'id = ?',
      whereArgs: [id],
    );
    if (updated == 0) await txn.insert(table, row);
  }

  Future<void> _insertAll(
    Transaction txn,
    String table,
    Object? values, {
    bool replace = false,
  }) async {
    for (final row in _mapList(values, table)) {
      await txn.insert(
        table,
        row,
        conflictAlgorithm: replace
            ? ConflictAlgorithm.replace
            : ConflictAlgorithm.ignore,
      );
    }
  }
}

enum _ImportResult { imported, merged, skipped }

Map<String, List<Map<String, Object?>>> _rowsBy(
  List<Map<String, Object?>> rows,
  String key, {
  bool removeKey = false,
}) {
  final grouped = <String, List<Map<String, Object?>>>{};
  for (final row in rows) {
    final value = row[key];
    if (value is! String) continue;
    final exported = removeKey
        ? (Map<String, Object?>.from(row)..remove(key))
        : row;
    (grouped[value] ??= []).add(exported);
  }
  return grouped;
}

Future<bool> _exists(DatabaseExecutor db, String table, Object? id) async {
  if (id is! String || id.isEmpty) return false;
  return Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM $table WHERE id = ?', [id]),
      ) !=
      0;
}

List<Map<String, Object?>> _mapList(
  Object? value,
  String name, {
  bool required = false,
}) {
  if (value == null && !required) return [];
  if (value is! List) throw FormatException('Backup $name must be a list.');
  try {
    return value
        .map((item) => Map<String, Object?>.from(item! as Map))
        .toList();
  } on Object {
    throw FormatException('Backup $name contains an invalid row.');
  }
}

String _requiredString(Object? value, String name) {
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('$name is missing.');
  }
  return value.trim();
}

void _validateOptionalStringField(
  Map<String, Object?> row,
  String key,
  String name,
) {
  if (row[key] != null && row[key] is! String) {
    throw FormatException('$name must be a string or null.');
  }
}

void _validateOptionalDateTimeField(
  Map<String, Object?> row,
  String key,
  String name,
) {
  final value = row[key];
  if (value != null && (value is! String || DateTime.tryParse(value) == null)) {
    throw FormatException('$name is invalid.');
  }
}

void _validateUniqueOptionalId(
  Map<String, Object?> row,
  Set<String> ids,
  String name,
) {
  if (row['id'] == null) return;
  final id = _requiredString(row['id'], '$name id');
  if (!ids.add(id)) {
    throw FormatException('Backup contains duplicate $name ids.');
  }
}

String? _optionalString(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

String? _dateTimeString(Object? value) {
  final text = _optionalString(value);
  return text != null && DateTime.tryParse(text) != null ? text : null;
}

String _dateKey(Object? value, String occurredAt) {
  final text = _optionalString(value) ?? occurredAt.substring(0, 10);
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
  if (match == null) {
    throw const FormatException('Entry date is invalid.');
  }
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (year < 1) throw const FormatException('Entry date is invalid.');
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    throw const FormatException('Entry date is invalid.');
  }
  return text;
}

bool _truthy(Object? value) => value == true || value == 1;

String _mergeContent(String existing, String incoming, String occurredAt) {
  final previous = existing.trim();
  final next = incoming.trim();
  if (previous.isEmpty) return next;
  if (next.isEmpty || previous == next || previous.contains(next)) {
    return previous;
  }
  final time = DateTime.tryParse(occurredAt);
  final label = time == null
      ? 'Imported entry'
      : '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  return '$previous\n\n---\n\n### $label\n\n$next';
}

String? _mergeOptionalText(String? existing, String? incoming) {
  final values = {?_optionalString(existing), ?_optionalString(incoming)};
  return values.isEmpty ? null : values.join('\n\n');
}

int? _optionalNonNegativeInt(Object? value, String field) {
  if (value == null) return null;
  if (value is! int || value < 0) {
    throw FormatException('$field must be a non-negative integer or null.');
  }
  return value;
}

num? _optionalNonNegativeNumber(Object? value, String field) {
  if (value == null) return null;
  if (value is! num || !value.isFinite || value < 0) {
    throw FormatException('$field must be a non-negative number or null.');
  }
  return value;
}

bool _safeRelativePath(String value) =>
    value.isNotEmpty &&
    !value.startsWith('/') &&
    !RegExp(r'^[A-Za-z]:[/\\]').hasMatch(value) &&
    !value.split(RegExp(r'[/\\]')).contains('..');

String? _bioText(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

String? _validBirthDate(Object? value) {
  final text = _bioText(value);
  if (text == null) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (year < 1) return null;
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) return null;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return date.isAfter(today) ? null : text;
}

Map<String, Object?> _portablePreference(Map<String, Object?> row) {
  final portable = Map<String, Object?>.from(row);
  if (_deviceEnablePreferenceKeys.contains(portable['key'])) {
    portable['value'] = 'false';
  }
  return portable;
}

Map<String, String> _importBio(Object? value) {
  if (value is! Map) {
    throw const FormatException('Backup bio must be an object.');
  }
  late final Map<String, Object?> bio;
  try {
    bio = Map<String, Object?>.from(value);
  } on Object {
    throw const FormatException('Backup bio contains an invalid field.');
  }

  String field(String key) {
    final value = bio[key];
    if (value == null) return '';
    if (value is! String) {
      throw FormatException('Backup bio $key must be a string or null.');
    }
    return value.trim();
  }

  final birthDate = field('dateOfBirth');
  if (birthDate.isNotEmpty && _validBirthDate(birthDate) == null) {
    throw const FormatException('Backup bio date of birth is invalid.');
  }
  return {
    'bio_name': field('name'),
    'bio_date_of_birth': birthDate,
    'bio_gender': field('gender'),
  };
}

Object? _labels(Object? value) => value is String ? _decode(value) : value;
Object? _decode(String value) {
  try {
    return value.isEmpty ? null : jsonDecode(value);
  } on FormatException {
    return null;
  }
}
