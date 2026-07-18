String dateKey(DateTime value) {
  final local = value.toLocal();
  return '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
}

String todayKey([DateTime? now]) => dateKey(now ?? DateTime.now());

String longDate([DateTime? value]) {
  const weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  final date = (value ?? DateTime.now()).toLocal();
  return '${weekdays[date.weekday - 1]}, ${months[date.month - 1]} ${date.day}';
}

String addDays(String key, int days) {
  final date = DateTime.parse(key);
  return dateKey(DateTime(date.year, date.month, date.day + days));
}

String mondayOfWeek(String key) {
  final date = DateTime.parse(key);
  return addDays(key, -(date.weekday - DateTime.monday));
}

int calculateStreak(Iterable<String> input, {String? today}) {
  final dates = input.toSet();
  if (dates.isEmpty) return 0;
  final current = today ?? todayKey();
  var cursor = dates.contains(current) ? current : addDays(current, -1);
  var streak = 0;
  while (dates.contains(cursor)) {
    streak++;
    cursor = addDays(cursor, -1);
  }
  return streak;
}
