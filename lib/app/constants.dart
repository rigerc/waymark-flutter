import 'package:flutter/material.dart';

class MoodOption {
  const MoodOption(this.score, this.label, this.icon, this.color);

  final int score;
  final String label;
  final IconData icon;
  final Color color;
}

const moods = [
  MoodOption(1, 'Heavy', Icons.thunderstorm_outlined, Color(0xFF5E6FA8)),
  MoodOption(2, 'Low', Icons.water_drop_outlined, Color(0xFF2E9B8F)),
  MoodOption(3, 'Steady', Icons.cloud_outlined, Color(0xFFE5A93C)),
  MoodOption(4, 'Bright', Icons.wb_cloudy_outlined, Color(0xFF7FB24C)),
  MoodOption(5, 'Glowing', Icons.wb_sunny_outlined, Color(0xFFF0628A)),
];

const preferenceDefaults = <String, String>{
  'bio_name': '',
  'bio_date_of_birth': '',
  'bio_gender': '',
  'theme': 'dark',
  'mood_icon_set': 'facial',
  'today_mood_background_enabled': 'true',
  'entry_mood_graph_enabled': 'true',
  'health_enabled': 'false',
  'weather_enabled': 'false',
  'streak_enabled': 'true',
  'journal_placeholder_text': 'What would you like to remember about today?',
  'reminder_enabled': 'false',
  'reminder_time': '20:00',
  'reminder_title': "How's your day going?",
  'reminder_body': 'Take a moment to log your mood in Waymark.',
};
