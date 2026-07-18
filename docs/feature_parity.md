# Waymark Expo → Flutter parity contract

`waymark2/` is the behavior reference. Flutter may redesign presentation but must preserve these mobile behaviors.

Each date has one active entry shared by Today, Journal, insights, backup, and import. Additional same-day mood check-ins update that entry's summary mood and append to its mood history without replacing its reflection fields.

- [ ] Today: quick mood log, multiple daily check-ins, entry, weekly recap, on-this-day, goal summary, recent paging
- [ ] Journal: search, important filter, paging, edit, soft delete, photos
- [ ] Entry: title/date/mood/markdown, autosave, guided flow, prompts, important reason, activities, sliders/notes, affirmation, health, weather, photos
- [ ] Goals: CRUD, weekly frequency, manual completion, linked-activity auto tracking, streak
- [ ] Insights: overview, timeframes, mood/activity/prompt breakdowns, activity detail, achievements
- [ ] Settings: Bio, appearance, affirmations, reminders, PIN, journal, health, weather, prompts, groups/options/sliders, data, support, reset
- [ ] Platform: HealthKit, Health Connect, notifications, coarse location/Open-Meteo, camera/library, secure PIN, haptics
- [ ] Portability: Waymark JSON backup v1/v2/v3, photo archive v2, Daylio CSV
- [ ] Privacy: local-first, no account, no telemetry, weather is the only feature network request

## Explicit non-goals

- Web target
- Migrating the installed Expo SQLite/TinyBase database, photo directory, or secure-store PIN
- Pixel matching the Expo UI
