import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../data/database/app_database.dart';
import '../data/repositories/analytics_repository.dart';
import '../data/repositories/backup_repository.dart';
import '../data/repositories/entry_repository.dart';
import '../data/repositories/goal_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../data/services/archive_service.dart';
import '../data/services/daylio_import_service.dart';
import '../data/services/platform_services.dart';
import '../data/services/reminder_service.dart';

class AppDependencies {
  AppDependencies._(
    this.database, {
    WeatherService? weatherService,
    HealthService? healthService,
    PhotoService? photoService,
    PinService? pinService,
    ReminderService? reminderService,
    ArchiveService? archiveService,
  }) : entries = EntryRepository(database),
       settings = SettingsRepository(database),
       goals = GoalRepository(database),
       analytics = AnalyticsRepository(database),
       photos = photoService ?? PhotoService(),
       pin = pinService ?? PinService(),
       reminders = reminderService ?? ReminderService(),
       weather = weatherService ?? WeatherService(),
       health = healthService ?? HealthService(),
       backups = BackupRepository(database),
       archives = archiveService ?? ArchiveService(BackupRepository(database)),
       daylio = DaylioImportService(database);

  final AppDatabase database;
  final EntryRepository entries;
  final SettingsRepository settings;
  final GoalRepository goals;
  final AnalyticsRepository analytics;
  final PhotoService photos;
  final PinService pin;
  final ReminderService reminders;
  final WeatherService weather;
  final HealthService health;
  final BackupRepository backups;
  final ArchiveService archives;
  final DaylioImportService daylio;

  static Future<AppDependencies> open() async {
    final databases = await getDatabasesPath();
    final seeds = await rootBundle.loadString(
      'assets/data/default_groups.json',
    );
    return AppDependencies._(
      await AppDatabase.open(
        factory: databaseFactory,
        path: path.join(databases, 'waymark.db'),
        defaultGroupsJson: seeds,
      ),
    );
  }

  static AppDependencies forDatabase(
    AppDatabase database, {
    WeatherService? weather,
    HealthService? health,
    PhotoService? photos,
    PinService? pin,
    ReminderService? reminders,
    ArchiveService? archives,
  }) => AppDependencies._(
    database,
    weatherService: weather,
    healthService: health,
    photoService: photos,
    pinService: pin,
    reminderService: reminders,
    archiveService: archives,
  );
}
