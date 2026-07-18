class DaylioScale {
  const DaylioScale({
    required this.name,
    required this.label,
    required this.value,
    required this.max,
  });

  final String name;
  final String label;
  final int value;
  final int max;
}

class DaylioRow {
  const DaylioRow({
    required this.dateKey,
    required this.occurredAt,
    required this.moodName,
    required this.mood,
    required this.activities,
    required this.scales,
    required this.noteTitle,
    required this.note,
  });

  final String dateKey;
  final DateTime occurredAt;
  final String moodName;
  final int? mood;
  final List<String> activities;
  final List<DaylioScale> scales;
  final String noteTitle;
  final String note;
}

class DaylioAnalysis {
  const DaylioAnalysis({
    required this.rows,
    required this.unknownMoods,
    required this.newActivities,
    required this.newSliders,
  });

  final List<DaylioRow> rows;
  final List<String> unknownMoods;
  final List<String> newActivities;
  final List<String> newSliders;
}

List<DaylioRow> parseDaylioCsv(String source) {
  final rows = _csv(source);
  if (rows.isEmpty) return [];
  final headers = rows.first
      .map((value) => value.trim().toLowerCase())
      .toList();
  String value(List<String> row, String name) {
    final index = headers.indexOf(name);
    return index < 0 || index >= row.length ? '' : row[index].trim();
  }

  final result = <DaylioRow>[];
  for (final row in rows.skip(1)) {
    if (row.every((field) => field.trim().isEmpty)) continue;
    final rawDate = value(row, 'full_date').isNotEmpty
        ? value(row, 'full_date')
        : value(row, 'date');
    final parsedDate = DateTime.tryParse(rawDate.replaceAll('.', '-'));
    final moodName = value(row, 'mood').toLowerCase();
    if (parsedDate == null || moodName.isEmpty) continue;
    final dateKey =
        '${parsedDate.year.toString().padLeft(4, '0')}-'
        '${parsedDate.month.toString().padLeft(2, '0')}-'
        '${parsedDate.day.toString().padLeft(2, '0')}';
    final timeMatch = RegExp(
      r'^(\d{1,2}):(\d{2})$',
    ).firstMatch(value(row, 'time'));
    final hour = int.tryParse(timeMatch?.group(1) ?? '') ?? 0;
    final minute = int.tryParse(timeMatch?.group(2) ?? '') ?? 0;
    if (hour > 23 || minute > 59) continue;
    result.add(
      DaylioRow(
        dateKey: dateKey,
        occurredAt: DateTime(
          parsedDate.year,
          parsedDate.month,
          parsedDate.day,
          hour,
          minute,
        ),
        moodName: moodName,
        mood: mapDaylioMood(moodName),
        activities: _pipeList(value(row, 'activities')),
        scales: _pipeList(
          value(row, 'scales'),
        ).map(_parseScale).whereType<DaylioScale>().toList(),
        noteTitle: value(row, 'note_title'),
        note: htmlToMarkdown(value(row, 'note')),
      ),
    );
  }
  return result;
}

DaylioAnalysis analyzeDaylioRows(
  List<DaylioRow> rows, {
  Iterable<String> existingActivities = const [],
  Iterable<String> existingSliders = const [],
}) {
  final activities = existingActivities
      .map((name) => name.toLowerCase())
      .toSet();
  final sliders = existingSliders.map((name) => name.toLowerCase()).toSet();
  final unknownMoods = <String>{};
  final newActivities = <String>{};
  final newSliders = <String>{};
  for (final row in rows) {
    if (row.mood == null) unknownMoods.add(row.moodName);
    for (final name in row.activities) {
      if (!activities.contains(name.toLowerCase())) newActivities.add(name);
    }
    for (final scale in row.scales) {
      if (!sliders.contains(scale.name.toLowerCase())) {
        newSliders.add(scale.name);
      }
    }
  }
  return DaylioAnalysis(
    rows: rows,
    unknownMoods: unknownMoods.toList(),
    newActivities: newActivities.toList(),
    newSliders: newSliders.toList(),
  );
}

int? mapDaylioMood(String name) => const {
  'rad': 5,
  'great': 5,
  'good': 4,
  'meh': 3,
  'okay': 3,
  'ok': 3,
  'bad': 2,
  'awful': 1,
  'terrible': 1,
}[name.toLowerCase().trim()];

String htmlToMarkdown(String value) => value
    .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
    .replaceAllMapped(
      RegExp(r'<(?:b|strong)>([\s\S]*?)</(?:b|strong)>', caseSensitive: false),
      (match) => '**${match.group(1)}**',
    )
    .replaceAllMapped(
      RegExp(r'<(?:i|em)>([\s\S]*?)</(?:i|em)>', caseSensitive: false),
      (match) => '_${match.group(1)}_',
    )
    .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&nbsp;', ' ')
    .trim();

DaylioScale? _parseScale(String value) {
  final match = RegExp(
    r'^(.+?):\s+(.+?)\s+(\d+)/(\d+)$',
  ).firstMatch(value.trim());
  if (match == null) return null;
  final score = int.tryParse(match.group(3)!);
  final max = int.tryParse(match.group(4)!);
  if (score == null || max == null || max < 1 || score < 0 || score > max) {
    return null;
  }
  return DaylioScale(
    name: match.group(1)!.trim(),
    label: match.group(2)!.trim(),
    value: score,
    max: max,
  );
}

List<String> _pipeList(String value) => value
    .split('|')
    .map((item) => item.trim())
    .where((item) => item.isNotEmpty)
    .toList();

List<List<String>> _csv(String source) {
  final rows = <List<String>>[];
  var row = <String>[];
  var field = StringBuffer();
  var quoted = false;
  for (var index = 0; index < source.length; index++) {
    final char = source[index];
    if (char == '"') {
      if (quoted && index + 1 < source.length && source[index + 1] == '"') {
        field.write('"');
        index++;
      } else {
        quoted = !quoted;
      }
    } else if (char == ',' && !quoted) {
      row.add(field.toString());
      field = StringBuffer();
    } else if ((char == '\n' || char == '\r') && !quoted) {
      if (char == '\r' &&
          index + 1 < source.length &&
          source[index + 1] == '\n') {
        index++;
      }
      row.add(field.toString());
      field = StringBuffer();
      rows.add(row);
      row = [];
    } else {
      field.write(char);
    }
  }
  if (quoted) throw const FormatException('CSV contains an unclosed quote.');
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}
