import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/models.dart';
import '../database/app_database.dart';

class SettingsRepository {
  SettingsRepository(
    this._appDatabase, {
    String Function(String prefix)? createId,
  }) : _createId = createId ?? ((prefix) => '$prefix-${const Uuid().v4()}');

  final AppDatabase _appDatabase;
  final String Function(String prefix) _createId;
  Database get _db => _appDatabase.database;

  Future<List<EntryGroup>> groups() async {
    final groupRows = await _db.query('groups', orderBy: 'sort_order, name');
    final optionRows = await _db.query(
      'group_options',
      orderBy: 'sort_order, name',
    );
    return groupRows.map((row) {
      final id = row['id']! as String;
      return EntryGroup(
        id: id,
        name: row['name']! as String,
        color: row['color'] as String?,
        icon: row['icon'] as String?,
        sortOrder: row['sort_order']! as int,
        type: row['type'] == 'slider' ? GroupType.slider : GroupType.category,
        sliderMin: row['slider_min'] as int?,
        sliderMax: row['slider_max'] as int?,
        sliderLabels: row['slider_labels'] == null
            ? null
            : (jsonDecode(row['slider_labels']! as String) as List<Object?>)
                  .cast<String>(),
        description: row['description'] as String?,
        createdAt: DateTime.parse(row['created_at']! as String),
        options: optionRows
            .where((option) => option['group_id'] == id)
            .map(_mapOption)
            .toList(),
      );
    }).toList();
  }

  Future<GroupOption> addOption(
    String groupId,
    String name, {
    String? icon,
  }) async {
    final cleaned = name.trim();
    if (cleaned.isEmpty) throw ArgumentError('Activity name is required.');
    final group = (await _db.query(
      'groups',
      where: 'id = ?',
      whereArgs: [groupId],
      limit: 1,
    )).firstOrNull;
    if (group == null) throw StateError('Activity group not found.');
    final count =
        Sqflite.firstIntValue(
          await _db.rawQuery(
            'SELECT COUNT(*) FROM group_options WHERE group_id = ?',
            [groupId],
          ),
        ) ??
        0;
    final row = {
      'id': _createId('option'),
      'group_id': groupId,
      'name': cleaned,
      'icon': icon ?? group['icon'],
      'sort_order': count,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    await _db.insert('group_options', row);
    return _mapOption(row);
  }

  Future<void> updateOption(
    String id, {
    required String name,
    String? icon,
  }) async {
    final cleaned = name.trim();
    if (cleaned.isEmpty) throw ArgumentError('Activity name is required.');
    await _db.update(
      'group_options',
      {'name': cleaned, 'icon': ?icon},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteOption(String id) =>
      _db.delete('group_options', where: 'id = ?', whereArgs: [id]);

  Future<EntryGroup> addSlider({
    required String name,
    required int min,
    required int max,
    List<String>? labels,
    String? color,
    String? icon,
  }) async {
    final cleaned = name.trim();
    if (cleaned.isEmpty) throw ArgumentError('Slider name is required.');
    _validateSlider(min, max, labels);
    final count =
        Sqflite.firstIntValue(
          await _db.rawQuery('SELECT COUNT(*) FROM groups'),
        ) ??
        0;
    final row = {
      'id': _createId('group'),
      'name': cleaned,
      'color': color,
      'icon': icon ?? 'Target',
      'sort_order': count,
      'type': 'slider',
      'slider_min': min,
      'slider_max': max,
      'slider_labels': labels == null ? null : jsonEncode(labels),
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    await _db.insert('groups', row);
    return (await groups()).firstWhere((group) => group.id == row['id']);
  }

  Future<void> updateGroup(
    String id, {
    String? name,
    String? color,
    String? icon,
    String? description,
    int? sliderMin,
    int? sliderMax,
    List<String>? sliderLabels,
  }) async {
    if (sliderMin != null && sliderMax != null) {
      _validateSlider(sliderMin, sliderMax, sliderLabels);
    }
    await _db.update(
      'groups',
      {
        if (name != null) 'name': name.trim(),
        'color': ?color,
        'icon': ?icon,
        if (description != null) 'description': description.trim(),
        'slider_min': ?sliderMin,
        'slider_max': ?sliderMax,
        if (sliderLabels != null)
          'slider_labels': jsonEncode(
            sliderLabels.map((label) => label.trim()).toList(),
          ),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (sliderMin != null && sliderMax != null) {
      await _db.rawUpdate(
        'UPDATE entry_slider_values SET value = MAX(?, MIN(?, value)) WHERE group_id = ?',
        [sliderMin, sliderMax, id],
      );
    }
  }

  void _validateSlider(int min, int max, List<String>? labels) {
    if (min >= max) {
      throw ArgumentError('Slider minimum must be less than maximum.');
    }
    if (labels != null && labels.length != max - min + 1) {
      throw ArgumentError('Slider label count must be ${max - min + 1}.');
    }
  }

  Future<void> deleteGroup(String id) =>
      _db.delete('groups', where: 'id = ?', whereArgs: [id]);

  Future<void> deleteGroupsAndActivities() async {
    await _db.delete('groups');
  }

  Future<List<Prompt>> prompts() async => (await _db.query(
    'prompts',
    orderBy: 'sort_order, created_at',
  )).map(_mapPrompt).toList();

  Future<Prompt> addPrompt(
    String question, {
    String? color,
    String? icon,
  }) async {
    final cleaned = question.trim();
    if (cleaned.isEmpty) throw ArgumentError('Prompt question is required.');
    final count =
        Sqflite.firstIntValue(
          await _db.rawQuery('SELECT COUNT(*) FROM prompts'),
        ) ??
        0;
    final row = {
      'id': _createId('prompt'),
      'question': cleaned,
      'color': color,
      'icon': icon,
      'sort_order': count,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    await _db.insert('prompts', row);
    return _mapPrompt(row);
  }

  Future<void> updatePrompt(
    String id, {
    required String question,
    String? color,
    String? icon,
  }) async {
    final cleaned = question.trim();
    if (cleaned.isEmpty) throw ArgumentError('Prompt question is required.');
    await _db.update(
      'prompts',
      {'question': cleaned, 'color': ?color, 'icon': ?icon},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deletePrompt(String id) =>
      _db.delete('prompts', where: 'id = ?', whereArgs: [id]);

  Future<String> preference(String key, {String fallback = ''}) async {
    final rows = await _db.query(
      'preferences',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? fallback : rows.first['value']! as String;
  }

  Future<void> setPreference(String key, String value) =>
      _db.insert('preferences', {
        'key': key,
        'value': value,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);

  GroupOption _mapOption(Map<String, Object?> row) => GroupOption(
    id: row['id']! as String,
    groupId: row['group_id']! as String,
    name: row['name']! as String,
    icon: row['icon'] as String?,
    sortOrder: row['sort_order']! as int,
    createdAt: DateTime.parse(row['created_at']! as String),
  );
  Prompt _mapPrompt(Map<String, Object?> row) => Prompt(
    id: row['id']! as String,
    question: row['question']! as String,
    color: row['color'] as String?,
    icon: row['icon'] as String?,
    sortOrder: row['sort_order']! as int,
    createdAt: DateTime.parse(row['created_at']! as String),
  );
}
