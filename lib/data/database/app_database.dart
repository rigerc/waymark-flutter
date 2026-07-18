import 'dart:convert';

import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase._(this.database, this._defaultGroupsJson);

  final Database database;
  final String? _defaultGroupsJson;

  static Future<AppDatabase> open({
    required DatabaseFactory factory,
    required String path,
    String? defaultGroupsJson,
  }) async {
    final database = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          await _createSchema(db);
          await _seed(db, defaultGroupsJson);
        },
        onUpgrade: _upgrade,
      ),
    );
    return AppDatabase._(database, defaultGroupsJson);
  }

  Future<void> close() => database.close();

  Future<void> reset() async {
    await database.transaction((txn) async {
      for (final table in _userTables) {
        await txn.delete(table);
      }
      await _seed(txn, _defaultGroupsJson);
    });
  }

  static const _userTables = [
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

  static Future<void> _upgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE mood_entries ADD COLUMN health_steps INTEGER CHECK (health_steps >= 0)',
      );
      await db.execute(
        'ALTER TABLE mood_entries ADD COLUMN health_active_calories REAL CHECK (health_active_calories >= 0)',
      );
      await db.execute(
        'ALTER TABLE mood_entries ADD COLUMN health_distance_meters REAL CHECK (health_distance_meters >= 0)',
      );
      await db.execute(
        'ALTER TABLE mood_entries ADD COLUMN health_workouts INTEGER CHECK (health_workouts >= 0)',
      );
      await db.execute('DROP TABLE IF EXISTS achievements');
    }
  }

  static Future<void> _createSchema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE mood_entries (
        id TEXT PRIMARY KEY,
        title TEXT,
        mood_score INTEGER CHECK (mood_score BETWEEN 1 AND 5),
        mood_label TEXT,
        content TEXT NOT NULL DEFAULT '',
        date_key TEXT NOT NULL,
        occurred_at TEXT NOT NULL,
        is_important INTEGER NOT NULL DEFAULT 0 CHECK (is_important IN (0, 1)),
        important_reason TEXT,
        weather_temp_c REAL,
        weather_code INTEGER,
        weather_condition TEXT,
        health_steps INTEGER CHECK (health_steps >= 0),
        health_active_calories REAL CHECK (health_active_calories >= 0),
        health_distance_meters REAL CHECK (health_distance_meters >= 0),
        health_workouts INTEGER CHECK (health_workouts >= 0),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT
      )
    ''');
    await db.execute(
      "CREATE UNIQUE INDEX mood_entries_active_date_unique ON mood_entries(date_key) WHERE deleted_at IS NULL",
    );
    await db.execute(
      'CREATE INDEX mood_entries_date_idx ON mood_entries(date_key DESC, occurred_at DESC)',
    );

    await db.execute(
      'CREATE TABLE tags (id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE, color TEXT, created_at TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE entry_tags (entry_id TEXT NOT NULL REFERENCES mood_entries(id) ON DELETE CASCADE, tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE, PRIMARY KEY (entry_id, tag_id))',
    );
    await db.execute(
      'CREATE TABLE entry_mood_logs (id TEXT PRIMARY KEY, entry_id TEXT NOT NULL REFERENCES mood_entries(id) ON DELETE CASCADE, mood_score INTEGER NOT NULL CHECK (mood_score BETWEEN 1 AND 5), logged_at TEXT NOT NULL)',
    );

    await db.execute(
      "CREATE TABLE groups (id TEXT PRIMARY KEY, name TEXT NOT NULL, color TEXT, icon TEXT, sort_order INTEGER NOT NULL DEFAULT 0, type TEXT NOT NULL CHECK (type IN ('category', 'slider')), slider_min INTEGER, slider_max INTEGER, slider_labels TEXT, description TEXT, created_at TEXT NOT NULL, CHECK (type = 'category' OR (slider_min IS NOT NULL AND slider_max IS NOT NULL AND slider_min < slider_max)))",
    );
    await db.execute(
      'CREATE TABLE group_options (id TEXT PRIMARY KEY, group_id TEXT NOT NULL REFERENCES groups(id) ON DELETE CASCADE, name TEXT NOT NULL, icon TEXT, sort_order INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, UNIQUE (group_id, name COLLATE NOCASE))',
    );
    await db.execute(
      "CREATE TABLE entry_selections (entry_id TEXT NOT NULL REFERENCES mood_entries(id) ON DELETE CASCADE, option_id TEXT NOT NULL REFERENCES group_options(id) ON DELETE CASCADE, created_at TEXT NOT NULL, source TEXT NOT NULL DEFAULT 'user', PRIMARY KEY (entry_id, option_id))",
    );
    await db.execute(
      'CREATE TABLE entry_slider_values (id TEXT PRIMARY KEY, entry_id TEXT NOT NULL REFERENCES mood_entries(id) ON DELETE CASCADE, group_id TEXT NOT NULL REFERENCES groups(id) ON DELETE CASCADE, value INTEGER NOT NULL, notes TEXT, created_at TEXT NOT NULL, UNIQUE (entry_id, group_id))',
    );

    await db.execute(
      'CREATE TABLE preferences (key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE prompts (id TEXT PRIMARY KEY, question TEXT NOT NULL, color TEXT, icon TEXT, sort_order INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE entry_prompt_answers (id TEXT PRIMARY KEY, entry_id TEXT NOT NULL REFERENCES mood_entries(id) ON DELETE CASCADE, prompt_id TEXT NOT NULL REFERENCES prompts(id) ON DELETE CASCADE, answer TEXT NOT NULL, created_at TEXT NOT NULL, UNIQUE (entry_id, prompt_id))',
    );
    await db.execute(
      'CREATE TABLE entry_photos (id TEXT PRIMARY KEY, entry_id TEXT NOT NULL REFERENCES mood_entries(id) ON DELETE CASCADE, relative_path TEXT NOT NULL UNIQUE, mime_type TEXT, width INTEGER, height INTEGER, file_size INTEGER, sort_order INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL)',
    );

    await db.execute(
      'CREATE TABLE goals (id TEXT PRIMARY KEY, title TEXT NOT NULL, description TEXT, frequency_per_week INTEGER NOT NULL CHECK (frequency_per_week BETWEEN 1 AND 7), created_at TEXT NOT NULL, updated_at TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE goal_completions (id TEXT PRIMARY KEY, goal_id TEXT NOT NULL REFERENCES goals(id) ON DELETE CASCADE, date_key TEXT NOT NULL, created_at TEXT NOT NULL, UNIQUE (goal_id, date_key))',
    );
    await db.execute(
      'CREATE TABLE goal_activity_links (id TEXT PRIMARY KEY, goal_id TEXT NOT NULL REFERENCES goals(id) ON DELETE CASCADE, option_id TEXT NOT NULL REFERENCES group_options(id) ON DELETE CASCADE, created_at TEXT NOT NULL, UNIQUE (goal_id, option_id))',
    );
    await db.execute(
      'CREATE INDEX mood_logs_entry_idx ON entry_mood_logs(entry_id, logged_at DESC)',
    );
    await db.execute(
      'CREATE INDEX selections_option_idx ON entry_selections(option_id)',
    );
    await db.execute(
      'CREATE INDEX goal_completions_goal_idx ON goal_completions(goal_id, date_key DESC)',
    );
    await db.execute(
      'CREATE INDEX prompt_answers_entry_idx ON entry_prompt_answers(entry_id)',
    );
    await db.execute(
      'CREATE INDEX photos_entry_idx ON entry_photos(entry_id, sort_order)',
    );
  }

  static Future<void> _seed(DatabaseExecutor db, String? groupsJson) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await db.insert('prompts', {
      'id': 'prompt-default-worth-doing',
      'question': 'What was one thing worth doing today?',
      'color': '#6366f1',
      'icon': 'MessageCircle',
      'sort_order': 0,
      'created_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    if (groupsJson == null) return;
    final groups = (jsonDecode(groupsJson) as List<Object?>)
        .cast<Map<String, Object?>>();
    for (var index = 0; index < groups.length; index++) {
      final group = groups[index];
      await db.insert('groups', {
        'id': group['id'],
        'name': group['name'],
        'color': group['color'],
        'icon': group['icon'],
        'sort_order': index,
        'type': group['type'],
        'slider_min': group['min'],
        'slider_max': group['max'],
        'slider_labels': group['labels'] == null
            ? null
            : jsonEncode(group['labels']),
        'created_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      final options = (group['options'] as List<Object?>)
          .cast<Map<String, Object?>>();
      for (var optionIndex = 0; optionIndex < options.length; optionIndex++) {
        final option = options[optionIndex];
        final slug = (option['name']! as String)
            .toLowerCase()
            .replaceAll(RegExp('[^a-z0-9]+'), '-')
            .replaceAll(RegExp(r'^-|-$'), '');
        await db.insert('group_options', {
          'id': 'opt-${group['id']}-$slug',
          'group_id': group['id'],
          'name': option['name'],
          'icon': option['icon'],
          'sort_order': optionIndex,
          'created_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
  }
}
