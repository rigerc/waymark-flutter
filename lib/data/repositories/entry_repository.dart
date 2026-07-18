import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:synchronized/synchronized.dart';
import 'package:uuid/uuid.dart';

import '../../app/constants.dart';
import '../../domain/models/models.dart';
import '../database/app_database.dart';

class EntryInput {
  const EntryInput({
    required this.dateKey,
    this.title,
    this.moodScore,
    this.content = '',
    this.occurredAt,
    this.isImportant = false,
    this.importantReason,
    this.weatherTempC,
    this.weatherCode,
    this.weatherCondition,
    this.health,
    this.selectedOptionIds = const [],
    this.sliderValues = const {},
    this.sliderNotes = const {},
    this.promptAnswers = const {},
    this.photoRelativePaths = const [],
  });

  final String dateKey;
  final String? title;
  final MoodScore? moodScore;
  final String content;
  final DateTime? occurredAt;
  final bool isImportant;
  final String? importantReason;
  final double? weatherTempC;
  final int? weatherCode;
  final String? weatherCondition;
  final HealthSummary? health;
  final List<String> selectedOptionIds;
  final Map<String, int> sliderValues;
  final Map<String, String> sliderNotes;
  final Map<String, String> promptAnswers;
  final List<String> photoRelativePaths;
}

class EntryRepository {
  EntryRepository(this._appDatabase, {String Function(String prefix)? createId})
    : _createId = createId ?? ((prefix) => '$prefix-${const Uuid().v4()}');

  final AppDatabase _appDatabase;
  final String Function(String prefix) _createId;
  Database get _db => _appDatabase.database;

  // ponytail: one app-process lock is enough while database writes stay on the UI isolate.
  static final _saveLock = Lock();

  Future<MoodEntry?> save(EntryInput input, {String? id}) =>
      _saveLock.synchronized(() => _save(input, id: id));

  Future<MoodEntry?> _save(EntryInput input, {String? id}) async {
    final existing = id == null
        ? await getByDate(input.dateKey)
        : await get(id);
    if (id != null && existing == null) return null;
    if (id != null && existing!.dateKey != input.dateKey) {
      final conflict = await getByDate(input.dateKey);
      if (conflict != null && conflict.id != id) {
        throw StateError('Another entry already exists for that date.');
      }
    }
    final entryId = existing?.id ?? _createId('entry');
    final now = DateTime.now();
    final occurredAt = input.occurredAt ?? existing?.occurredAt ?? now;
    final previousMood = existing?.moodScore;
    final mergingDailyEntry = existing != null && id == null;
    final content = mergingDailyEntry
        ? _mergeContent(existing.content, input.content)
        : input.content.trim();
    final selectedOptionIds = input.selectedOptionIds.toSet();
    final sliderValues = {...input.sliderValues};
    final sliderNotes = {...input.sliderNotes};
    final promptAnswers = {...input.promptAnswers};
    final photoRelativePaths = input.photoRelativePaths.toSet();
    final existingPhotos = {
      for (final photo in existing?.photos ?? const <EntryPhoto>[])
        photo.relativePath: photo,
    };
    if (mergingDailyEntry) {
      final selections = await _db.query(
        'entry_selections',
        columns: ['option_id'],
        where: 'entry_id = ?',
        whereArgs: [entryId],
      );
      selectedOptionIds.addAll(
        selections.map((row) => row['option_id']! as String),
      );
      for (final row in await _db.query(
        'entry_slider_values',
        where: 'entry_id = ?',
        whereArgs: [entryId],
      )) {
        sliderValues.putIfAbsent(
          row['group_id']! as String,
          () => row['value']! as int,
        );
        if (row['notes'] != null) {
          sliderNotes.putIfAbsent(
            row['group_id']! as String,
            () => row['notes']! as String,
          );
        }
      }
      for (final row in await _db.query(
        'entry_prompt_answers',
        where: 'entry_id = ?',
        whereArgs: [entryId],
      )) {
        promptAnswers.putIfAbsent(
          row['prompt_id']! as String,
          () => row['answer']! as String,
        );
      }
      final photos = await _db.query(
        'entry_photos',
        columns: ['relative_path'],
        where: 'entry_id = ?',
        whereArgs: [entryId],
        orderBy: 'sort_order',
      );
      photoRelativePaths.addAll(
        photos.map((row) => row['relative_path']! as String),
      );
    }
    await _db.transaction((txn) async {
      final row = {
        'id': entryId,
        'title': mergingDailyEntry
            ? _clean(input.title) ?? existing.title
            : _clean(input.title),
        'mood_score': input.moodScore ?? previousMood,
        'mood_label': _moodLabel(input.moodScore ?? previousMood),
        'content': content,
        'date_key': input.dateKey,
        'occurred_at': occurredAt.toIso8601String(),
        'is_important': mergingDailyEntry
            ? (input.isImportant || existing.isImportant ? 1 : 0)
            : (input.isImportant ? 1 : 0),
        'important_reason': mergingDailyEntry
            ? _clean(input.importantReason) ?? existing.importantReason
            : _clean(input.importantReason),
        'weather_temp_c': input.weatherTempC ?? existing?.weatherTempC,
        'weather_code': input.weatherCode ?? existing?.weatherCode,
        'weather_condition':
            _clean(input.weatherCondition) ?? existing?.weatherCondition,
        'health_steps': input.health?.steps ?? existing?.health?.steps,
        'health_active_calories':
            input.health?.activeCalories ?? existing?.health?.activeCalories,
        'health_distance_meters':
            input.health?.distanceMeters ?? existing?.health?.distanceMeters,
        'health_workouts': input.health?.workouts ?? existing?.health?.workouts,
        'created_at':
            existing?.createdAt.toIso8601String() ?? now.toIso8601String(),
        'updated_at': now.toIso8601String(),
        'deleted_at': null,
      };
      if (existing == null) {
        await txn.insert('mood_entries', row);
      } else {
        await txn.update(
          'mood_entries',
          row,
          where: 'id = ?',
          whereArgs: [entryId],
        );
      }
      if (input.moodScore != null &&
          (existing == null || id == null || previousMood != input.moodScore)) {
        await txn.insert('entry_mood_logs', {
          'id': _createId('log'),
          'entry_id': entryId,
          'mood_score': input.moodScore,
          'logged_at': now.toIso8601String(),
        });
      }
      await _replaceLinks(
        txn,
        'entry_selections',
        entryId,
        'option_id',
        selectedOptionIds.toList(),
      );
      await txn.delete(
        'entry_slider_values',
        where: 'entry_id = ?',
        whereArgs: [entryId],
      );
      for (final value in sliderValues.entries) {
        await txn.insert('entry_slider_values', {
          'id': _createId('slider'),
          'entry_id': entryId,
          'group_id': value.key,
          'value': value.value,
          'notes': _clean(sliderNotes[value.key]),
          'created_at': now.toIso8601String(),
        });
      }
      await txn.delete(
        'entry_prompt_answers',
        where: 'entry_id = ?',
        whereArgs: [entryId],
      );
      for (final answer in promptAnswers.entries.where(
        (item) => item.value.trim().isNotEmpty,
      )) {
        await txn.insert('entry_prompt_answers', {
          'id': _createId('answer'),
          'entry_id': entryId,
          'prompt_id': answer.key,
          'answer': answer.value.trim(),
          'created_at': now.toIso8601String(),
        });
      }
      await txn.delete(
        'entry_photos',
        where: 'entry_id = ?',
        whereArgs: [entryId],
      );
      final orderedPhotos = photoRelativePaths.toList();
      for (var index = 0; index < orderedPhotos.length; index++) {
        final existingPhoto = existingPhotos[orderedPhotos[index]];
        await txn.insert('entry_photos', {
          'id': existingPhoto?.id ?? _createId('photo'),
          'entry_id': entryId,
          'relative_path': orderedPhotos[index],
          'mime_type': existingPhoto?.mimeType,
          'width': existingPhoto?.width,
          'height': existingPhoto?.height,
          'file_size': existingPhoto?.fileSize,
          'sort_order': index,
          'created_at':
              existingPhoto?.createdAt.toIso8601String() ??
              now.toIso8601String(),
        });
      }
    });
    return get(entryId);
  }

  Future<MoodEntry?> addMood(
    String key,
    MoodScore score, {
    DateTime? loggedAt,
  }) async {
    if (score < 1 || score > 5) throw ArgumentError.value(score, 'score');
    final existing = await getByDate(key);
    final time = loggedAt ?? DateTime.now();
    if (existing == null) {
      return save(EntryInput(dateKey: key, moodScore: score, occurredAt: time));
    }
    await _db.transaction((txn) async {
      await txn.update(
        'mood_entries',
        {
          'mood_score': score,
          'mood_label': _moodLabel(score),
          'updated_at': time.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [existing.id],
      );
      await txn.insert('entry_mood_logs', {
        'id': _createId('log'),
        'entry_id': existing.id,
        'mood_score': score,
        'logged_at': time.toIso8601String(),
      });
    });
    return get(existing.id);
  }

  Future<MoodEntry?> get(String id) async {
    final rows = await _db.query(
      'mood_entries',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _loadDetails(rows.first);
  }

  Future<MoodEntry?> getByDate(String key) async {
    final rows = await _db.query(
      'mood_entries',
      where: 'date_key = ? AND deleted_at IS NULL',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : _loadDetails(rows.first);
  }

  Future<List<MoodEntry>> list({
    String? query,
    bool importantOnly = false,
    String? startDate,
    String? endDate,
    int limit = 12,
    int offset = 0,
  }) async {
    final where = <String>['deleted_at IS NULL'];
    final args = <Object?>[];
    if (query?.trim().isNotEmpty ?? false) {
      where.add('(content LIKE ? OR title LIKE ? OR mood_label LIKE ?)');
      final value = '%${query!.trim()}%';
      args.addAll([value, value, value]);
    }
    if (importantOnly) where.add('is_important = 1');
    if (startDate != null) {
      where.add('date_key >= ?');
      args.add(startDate);
    }
    if (endDate != null) {
      where.add('date_key <= ?');
      args.add(endDate);
    }
    final rows = await _db.query(
      'mood_entries',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'date_key DESC, occurred_at DESC',
      limit: limit,
      offset: offset,
    );
    return _loadDetailsList(rows);
  }

  Future<List<MoodLog>> moodLogs(String entryId) async =>
      (await _moodLogsFor([entryId]))[entryId]!;

  Future<void> softDelete(String id, {DateTime? now}) async {
    final timestamp = (now ?? DateTime.now()).toUtc().toIso8601String();
    await _db.update(
      'mood_entries',
      {'deleted_at': timestamp, 'updated_at': timestamp},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> _replaceLinks(
    Transaction txn,
    String table,
    String entryId,
    String targetColumn,
    List<String> ids,
  ) async {
    await txn.delete(table, where: 'entry_id = ?', whereArgs: [entryId]);
    final now = DateTime.now().toUtc().toIso8601String();
    for (final targetId
        in ids.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet()) {
      await txn.insert(table, {
        'entry_id': entryId,
        targetColumn: targetId,
        'created_at': now,
        if (table == 'entry_selections') 'source': 'user',
      });
    }
  }

  Future<MoodEntry> _loadDetails(Map<String, Object?> row) async =>
      (await _loadDetailsList([row])).single;

  Future<List<MoodEntry>> _loadDetailsList(
    List<Map<String, Object?>> rows,
  ) async {
    if (rows.isEmpty) return [];
    final ids = rows.map((row) => row['id']! as String).toList();
    final selectedOptions = await _selectedOptionsFor(ids);
    final sliderValues = await _sliderValuesFor(ids);
    final moodLogs = await _moodLogsFor(ids);
    final promptAnswers = await _promptAnswersFor(ids);
    final photos = await _photosFor(ids);
    return [
      for (final row in rows)
        _withDetails(
          row,
          selectedOptions: selectedOptions[row['id']]!,
          sliderValues: sliderValues[row['id']]!,
          moodLogs: moodLogs[row['id']]!,
          promptAnswers: promptAnswers[row['id']]!,
          photos: photos[row['id']]!,
        ),
    ];
  }

  MoodEntry _withDetails(
    Map<String, Object?> row, {
    required List<GroupOption> selectedOptions,
    required List<SliderValue> sliderValues,
    required List<MoodLog> moodLogs,
    required List<PromptAnswer> promptAnswers,
    required List<EntryPhoto> photos,
  }) {
    final entry = _mapEntry(row);
    return MoodEntry(
      id: entry.id,
      title: entry.title,
      moodScore: entry.moodScore,
      moodLabel: entry.moodLabel,
      content: entry.content,
      dateKey: entry.dateKey,
      occurredAt: entry.occurredAt,
      isImportant: entry.isImportant,
      importantReason: entry.importantReason,
      weatherTempC: entry.weatherTempC,
      weatherCode: entry.weatherCode,
      weatherCondition: entry.weatherCondition,
      health: entry.health,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
      deletedAt: entry.deletedAt,
      selectedOptions: selectedOptions,
      sliderValues: sliderValues,
      moodLogs: moodLogs,
      promptAnswers: promptAnswers,
      photos: photos,
    );
  }

  String _placeholders(List<String> ids) =>
      List.filled(ids.length, '?').join(',');

  Map<String, List<T>> _emptyDetails<T>(List<String> ids) => {
    for (final id in ids) id: <T>[],
  };

  Future<Map<String, List<GroupOption>>> _selectedOptionsFor(
    List<String> ids,
  ) async {
    final result = _emptyDetails<GroupOption>(ids);
    final rows = await _db.rawQuery(
      'SELECT s.entry_id AS owner_entry_id, o.*, g.color AS group_color FROM group_options o JOIN entry_selections s ON s.option_id = o.id JOIN groups g ON g.id = o.group_id WHERE s.entry_id IN (${_placeholders(ids)}) ORDER BY s.entry_id, o.sort_order, o.name',
      ids,
    );
    for (final row in rows) {
      result[row['owner_entry_id']! as String]!.add(
        GroupOption(
          id: row['id']! as String,
          groupId: row['group_id']! as String,
          name: row['name']! as String,
          icon: row['icon'] as String?,
          groupColor: row['group_color'] as String?,
          sortOrder: row['sort_order']! as int,
          createdAt: DateTime.parse(row['created_at']! as String),
        ),
      );
    }
    return result;
  }

  Future<Map<String, List<SliderValue>>> _sliderValuesFor(
    List<String> ids,
  ) async {
    final result = _emptyDetails<SliderValue>(ids);
    final rows = await _db.rawQuery(
      'SELECT v.*, g.name AS group_name, g.color AS group_color, g.icon AS group_icon, g.slider_min, g.slider_max, g.slider_labels FROM entry_slider_values v JOIN groups g ON g.id = v.group_id WHERE v.entry_id IN (${_placeholders(ids)}) ORDER BY v.entry_id, g.sort_order, g.name',
      ids,
    );
    for (final row in rows) {
      result[row['entry_id']! as String]!.add(
        SliderValue(
          id: row['id']! as String,
          groupId: row['group_id']! as String,
          groupName: row['group_name']! as String,
          groupColor: row['group_color'] as String?,
          groupIcon: row['group_icon'] as String?,
          value: row['value']! as int,
          notes: row['notes'] as String?,
          sliderMin: row['slider_min']! as int,
          sliderMax: row['slider_max']! as int,
          sliderLabels: row['slider_labels'] == null
              ? null
              : (jsonDecode(row['slider_labels']! as String) as List<Object?>)
                    .cast<String>(),
        ),
      );
    }
    return result;
  }

  Future<Map<String, List<MoodLog>>> _moodLogsFor(List<String> ids) async {
    final result = _emptyDetails<MoodLog>(ids);
    final rows = await _db.rawQuery(
      'SELECT * FROM entry_mood_logs WHERE entry_id IN (${_placeholders(ids)}) ORDER BY entry_id, logged_at DESC',
      ids,
    );
    for (final row in rows) {
      final entryId = row['entry_id']! as String;
      result[entryId]!.add(
        MoodLog(
          id: row['id']! as String,
          entryId: entryId,
          moodScore: row['mood_score']! as int,
          loggedAt: DateTime.parse(row['logged_at']! as String),
        ),
      );
    }
    return result;
  }

  Future<Map<String, List<PromptAnswer>>> _promptAnswersFor(
    List<String> ids,
  ) async {
    final result = _emptyDetails<PromptAnswer>(ids);
    final rows = await _db.rawQuery(
      'SELECT a.entry_id, a.id, a.prompt_id, p.question, p.color, p.icon, a.answer FROM entry_prompt_answers a JOIN prompts p ON p.id = a.prompt_id WHERE a.entry_id IN (${_placeholders(ids)}) ORDER BY a.entry_id, p.sort_order, p.created_at',
      ids,
    );
    for (final row in rows) {
      result[row['entry_id']! as String]!.add(
        PromptAnswer(
          id: row['id']! as String,
          promptId: row['prompt_id']! as String,
          question: row['question']! as String,
          color: row['color'] as String?,
          icon: row['icon'] as String?,
          answer: row['answer']! as String,
        ),
      );
    }
    return result;
  }

  Future<Map<String, List<EntryPhoto>>> _photosFor(List<String> ids) async {
    final result = _emptyDetails<EntryPhoto>(ids);
    final rows = await _db.rawQuery(
      'SELECT * FROM entry_photos WHERE entry_id IN (${_placeholders(ids)}) ORDER BY entry_id, sort_order',
      ids,
    );
    for (final row in rows) {
      final entryId = row['entry_id']! as String;
      result[entryId]!.add(
        EntryPhoto(
          id: row['id']! as String,
          entryId: entryId,
          relativePath: row['relative_path']! as String,
          mimeType: row['mime_type'] as String?,
          width: row['width'] as int?,
          height: row['height'] as int?,
          fileSize: row['file_size'] as int?,
          sortOrder: row['sort_order']! as int,
          createdAt: DateTime.parse(row['created_at']! as String),
        ),
      );
    }
    return result;
  }

  MoodEntry _mapEntry(Map<String, Object?> row) => MoodEntry(
    id: row['id']! as String,
    title: row['title'] as String?,
    moodScore: row['mood_score'] as int?,
    moodLabel: row['mood_label'] as String?,
    content: row['content']! as String,
    dateKey: row['date_key']! as String,
    occurredAt: DateTime.parse(row['occurred_at']! as String),
    isImportant: row['is_important'] == 1,
    importantReason: row['important_reason'] as String?,
    weatherTempC: (row['weather_temp_c'] as num?)?.toDouble(),
    weatherCode: row['weather_code'] as int?,
    weatherCondition: row['weather_condition'] as String?,
    health: _mapHealth(row),
    createdAt: DateTime.parse(row['created_at']! as String),
    updatedAt: DateTime.parse(row['updated_at']! as String),
    deletedAt: row['deleted_at'] == null
        ? null
        : DateTime.parse(row['deleted_at']! as String),
  );
}

HealthSummary? _mapHealth(Map<String, Object?> row) {
  final steps = row['health_steps'] as int?;
  final activeCalories = (row['health_active_calories'] as num?)?.toDouble();
  final distanceMeters = (row['health_distance_meters'] as num?)?.toDouble();
  final workouts = row['health_workouts'] as int?;
  if (steps == null &&
      activeCalories == null &&
      distanceMeters == null &&
      workouts == null) {
    return null;
  }
  return HealthSummary(
    steps: steps,
    activeCalories: activeCalories,
    distanceMeters: distanceMeters,
    workouts: workouts ?? 0,
  );
}

String _mergeContent(String existing, String next) {
  final previous = existing.trim();
  final incoming = next.trim();
  if (incoming.isEmpty) return previous;
  if (previous.isEmpty || previous == incoming) return incoming;
  return '$previous\n\n---\n\n$incoming';
}

String? _clean(String? value) =>
    value?.trim().isEmpty ?? true ? null : value!.trim();
String? _moodLabel(int? score) => score == null
    ? null
    : moods.firstWhere((mood) => mood.score == score).label;
