enum GroupType { category, slider }

typedef MoodScore = int;

class GroupOption {
  const GroupOption({
    required this.id,
    required this.groupId,
    required this.name,
    this.icon,
    this.groupColor,
    required this.sortOrder,
    required this.createdAt,
  });

  final String id;
  final String groupId;
  final String name;
  final String? icon;
  final String? groupColor;
  final int sortOrder;
  final DateTime createdAt;
}

class EntryGroup {
  const EntryGroup({
    required this.id,
    required this.name,
    this.color,
    this.icon,
    required this.sortOrder,
    required this.type,
    this.sliderMin,
    this.sliderMax,
    this.sliderLabels,
    this.description,
    required this.createdAt,
    this.options = const [],
  });

  final String id;
  final String name;
  final String? color;
  final String? icon;
  final int sortOrder;
  final GroupType type;
  final int? sliderMin;
  final int? sliderMax;
  final List<String>? sliderLabels;
  final String? description;
  final DateTime createdAt;
  final List<GroupOption> options;
}

class MoodLog {
  const MoodLog({
    required this.id,
    required this.entryId,
    required this.moodScore,
    required this.loggedAt,
  });

  final String id;
  final String entryId;
  final MoodScore moodScore;
  final DateTime loggedAt;
}

class EntryPhoto {
  const EntryPhoto({
    required this.id,
    required this.entryId,
    required this.relativePath,
    this.mimeType,
    this.width,
    this.height,
    this.fileSize,
    required this.sortOrder,
    required this.createdAt,
  });

  final String id;
  final String entryId;
  final String relativePath;
  final String? mimeType;
  final int? width;
  final int? height;
  final int? fileSize;
  final int sortOrder;
  final DateTime createdAt;
}

class Prompt {
  const Prompt({
    required this.id,
    required this.question,
    this.color,
    this.icon,
    required this.sortOrder,
    required this.createdAt,
  });

  final String id;
  final String question;
  final String? color;
  final String? icon;
  final int sortOrder;
  final DateTime createdAt;
}

class PromptAnswer {
  const PromptAnswer({
    required this.id,
    required this.promptId,
    required this.question,
    this.color,
    this.icon,
    required this.answer,
  });

  final String id;
  final String promptId;
  final String question;
  final String? color;
  final String? icon;
  final String answer;
}

class SliderValue {
  const SliderValue({
    required this.id,
    required this.groupId,
    required this.groupName,
    this.groupColor,
    this.groupIcon,
    required this.value,
    this.notes,
    required this.sliderMin,
    required this.sliderMax,
    this.sliderLabels,
  });

  final String id;
  final String groupId;
  final String groupName;
  final String? groupColor;
  final String? groupIcon;
  final int value;
  final String? notes;
  final int sliderMin;
  final int sliderMax;
  final List<String>? sliderLabels;
}

class HealthSummary {
  const HealthSummary({
    this.steps,
    this.activeCalories,
    this.distanceMeters,
    this.workouts = 0,
  });

  final int? steps;
  final double? activeCalories;
  final double? distanceMeters;
  final int workouts;
}

class MoodEntry {
  const MoodEntry({
    required this.id,
    this.title,
    this.moodScore,
    this.moodLabel,
    required this.content,
    required this.dateKey,
    required this.occurredAt,
    this.isImportant = false,
    this.importantReason,
    this.weatherTempC,
    this.weatherCode,
    this.weatherCondition,
    this.health,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.selectedOptions = const [],
    this.sliderValues = const [],
    this.moodLogs = const [],
    this.promptAnswers = const [],
    this.photos = const [],
  });

  final String id;
  final String? title;
  final MoodScore? moodScore;
  final String? moodLabel;
  final String content;
  final String dateKey;
  final DateTime occurredAt;
  final bool isImportant;
  final String? importantReason;
  final double? weatherTempC;
  final int? weatherCode;
  final String? weatherCondition;
  final HealthSummary? health;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final List<GroupOption> selectedOptions;
  final List<SliderValue> sliderValues;
  final List<MoodLog> moodLogs;
  final List<PromptAnswer> promptAnswers;
  final List<EntryPhoto> photos;
}

class Goal {
  const Goal({
    required this.id,
    required this.title,
    this.description,
    required this.frequencyPerWeek,
    required this.streak,
    required this.createdAt,
    required this.updatedAt,
    this.alreadyCompletedToday = false,
    this.completionsThisWeek = 0,
    this.activityOptionIds = const [],
    this.activityOptionNames = const [],
  });

  final String id;
  final String title;
  final String? description;
  final int frequencyPerWeek;
  final int streak;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool alreadyCompletedToday;
  final int completionsThisWeek;
  final List<String> activityOptionIds;
  final List<String> activityOptionNames;

  bool get isActivityLinked => activityOptionIds.isNotEmpty;
}

class MoodSummary {
  const MoodSummary({
    required this.totalEntries,
    required this.averageMood,
    required this.bestMood,
    required this.currentStreak,
  });

  final int totalEntries;
  final double averageMood;
  final int bestMood;
  final int currentStreak;
}
