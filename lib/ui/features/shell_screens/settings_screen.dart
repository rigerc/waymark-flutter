part of '../shell_screens.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const groups = [
    (
      'Personalization',
      [
        (
          'appearance',
          Icons.palette_outlined,
          'Appearance',
          'Theme, mood icons, background, time, and streaks.',
        ),
      ],
    ),
    (
      'Check-ins',
      [
        (
          'reminders',
          Icons.notifications_none,
          'Reminders',
          'Daily reminder time, copy, and smart skip.',
        ),
        (
          'journal',
          Icons.menu_book_outlined,
          'Journal',
          'Placeholder text for new entries.',
        ),
      ],
    ),
    (
      'Context & tracking',
      [
        (
          'prompts',
          Icons.help_outline,
          'Prompts',
          'Create and edit reflection prompts.',
        ),
        (
          'groups',
          Icons.list_alt_outlined,
          'Groups & activities',
          'Manage activity groups and sliders.',
        ),
      ],
    ),
    (
      'Security & data',
      [
        (
          'privacy',
          Icons.lock_outline,
          'Privacy',
          'Set up the local PIN lock.',
        ),
        (
          'data',
          Icons.inventory_2_outlined,
          'Data',
          'Export, import, and migrate local data.',
        ),
        (
          'danger-zone',
          Icons.delete_outline,
          'Danger zone',
          'Delete setup data or all local data.',
        ),
      ],
    ),
    (
      'Support',
      [
        (
          'support',
          Icons.volunteer_activism_outlined,
          'Support resources',
          'Find help if you are going through a hard time.',
        ),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<SettingsViewModel>();
    return WaymarkScreen(
      title: 'Settings',
      subtitle: 'Choose a section to customize Waymark.',
      children: [
        const SectionTitle('Profile'),
        WaymarkCard(
          padding: EdgeInsets.zero,
          child: ListTile(
            key: const ValueKey('bio-settings-link'),
            minTileHeight: 68,
            leading: const Icon(Icons.person_outline),
            title: const Text('Bio'),
            subtitle: const Text('Name, date of birth, and gender.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const _SettingsSectionScreen(sectionId: 'bio'),
              ),
            ),
          ),
        ),
        const SectionTitle('Connected context'),
        WaymarkCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              SwitchListTile.adaptive(
                key: const ValueKey('health-settings-toggle'),
                secondary: const Icon(Icons.favorite_outline),
                title: const Text('Health'),
                subtitle: Text(
                  vm.pref('health_enabled') == 'true'
                      ? 'Enabled for new and edited entries.'
                      : 'Off · permission is requested when enabled.',
                ),
                value: vm.pref('health_enabled') == 'true',
                onChanged: vm.toggleHealth,
              ),
              const Divider(height: 1, indent: 56),
              SwitchListTile.adaptive(
                key: const ValueKey('weather-settings-toggle'),
                secondary: const Icon(Icons.cloud_outlined),
                title: const Text('Weather'),
                subtitle: Text(
                  vm.pref('weather_enabled') == 'true'
                      ? 'Enabled · approximate location is sent to Open-Meteo when logging or editing today.'
                      : 'Off · enabling sends approximate location to Open-Meteo when logging or editing today.',
                ),
                value: vm.pref('weather_enabled') == 'true',
                onChanged: vm.toggleWeather,
              ),
            ],
          ),
        ),
        if (vm.platformMessage != null)
          Semantics(
            liveRegion: true,
            child: WaymarkCard(child: Text(vm.platformMessage!)),
          ),
        for (final group in groups) ...[
          SectionTitle(group.$1),
          WaymarkCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < group.$2.length; i++) ...[
                  ListTile(
                    minTileHeight: 68,
                    leading: Icon(group.$2[i].$2),
                    title: Text(group.$2[i].$3),
                    subtitle: Text(group.$2[i].$4),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            _SettingsSectionScreen(sectionId: group.$2[i].$1),
                      ),
                    ),
                  ),
                  if (i < group.$2.length - 1)
                    const Divider(height: 1, indent: 56),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SettingsSectionScreen extends StatelessWidget {
  const _SettingsSectionScreen({required this.sectionId});
  final String sectionId;

  static const titles = {
    'bio': 'Bio',
    'appearance': 'Appearance',
    'reminders': 'Reminders',
    'journal': 'Journal',
    'prompts': 'Prompts',
    'groups': 'Groups & activities',
    'privacy': 'Privacy',
    'data': 'Data',
    'danger-zone': 'Danger zone',
    'support': 'Support resources',
  };

  static const _genderChoices = [
    '',
    'Woman',
    'Man',
    'Non-binary',
    'Prefer not to say',
    'Self-describe',
  ];

  TimeOfDay _reminderTime(String value) {
    final parts = value.split(':');
    final hour = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) : null;
    return hour != null && minute != null && hour < 24 && minute < 60
        ? TimeOfDay(hour: hour, minute: minute)
        : const TimeOfDay(hour: 20, minute: 0);
  }

  String _storedReminderTime(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  Future<String?> _text(
    BuildContext context,
    String title, {
    String value = '',
    int lines = 1,
  }) async {
    final fieldKey = GlobalKey<FormFieldState<String>>();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          key: fieldKey,
          initialValue: value,
          autofocus: true,
          minLines: lines,
          maxLines: lines,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, fieldKey.currentState?.value ?? value),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    return result?.trim();
  }

  Future<String?> _pin(BuildContext context, String title) async {
    final fieldKey = GlobalKey<FormFieldState<String>>();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          key: fieldKey,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          validator: (value) => RegExp(r'^\d{4,6}$').hasMatch(value ?? '')
              ? null
              : 'Enter 4–6 digits.',
          decoration: const InputDecoration(labelText: 'PIN'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (fieldKey.currentState?.validate() ?? false) {
                Navigator.pop(context, fieldKey.currentState!.value);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirm(
    BuildContext context,
    String title,
    String message,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ) ??
      false;

  DateTime? _birthDate(String value, {DateTime? maximum}) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    if (year < 1) return null;
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return maximum != null && date.isAfter(maximum) ? null : date;
  }

  Future<void> _pickBirthDate(
    BuildContext context,
    SettingsViewModel vm,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final selected = await showDatePicker(
      context: context,
      helpText: 'Select date of birth',
      initialDate:
          _birthDate(vm.pref('bio_date_of_birth'), maximum: today) ?? today,
      firstDate: DateTime(1),
      lastDate: today,
      currentDate: today,
    );
    if (selected != null) {
      await vm.set('bio_date_of_birth', dateKey(selected));
    }
  }

  Future<void> _editSlider(
    BuildContext context,
    SettingsViewModel vm, [
    EntryGroup? slider,
  ]) async {
    final name = TextEditingController(text: slider?.name ?? '');
    final min = TextEditingController(text: '${slider?.sliderMin ?? 1}');
    final max = TextEditingController(text: '${slider?.sliderMax ?? 5}');
    final labels = TextEditingController(
      text: slider?.sliderLabels?.join(', ') ?? '',
    );
    var icon = slider?.icon ?? 'Target';
    var color = waymarkColor(slider?.color, waymarkPalette.first);
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(slider == null ? 'New slider' : 'Edit slider'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final selected = await showWaymarkIconPicker(
                      context,
                      selected: icon,
                    );
                    if (selected != null) setState(() => icon = selected);
                  },
                  icon: Icon(waymarkIcon(icon)),
                  label: Text('Icon: $icon'),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Color',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final value in waymarkPalette)
                      IconButton(
                        tooltip: colorHex(value),
                        onPressed: () => setState(() => color = value),
                        icon: Icon(
                          value == color ? Icons.check_circle : Icons.circle,
                          color: value,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: min,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Minimum'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: max,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Maximum'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: labels,
                  decoration: const InputDecoration(
                    labelText: 'Labels (comma separated)',
                    hintText: 'Low, Medium, High',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final sliderName = name.text.trim();
    final sliderMin = int.tryParse(min.text);
    final sliderMax = int.tryParse(max.text);
    final sliderLabels = labels.text.trim().isEmpty
        ? null
        : labels.text.split(',').map((value) => value.trim()).toList();
    if (save != true ||
        sliderName.isEmpty ||
        sliderMin == null ||
        sliderMax == null) {
      return;
    }
    try {
      if (slider == null) {
        await vm.addSlider(
          name: sliderName,
          min: sliderMin,
          max: sliderMax,
          labels: sliderLabels,
          color: colorHex(color),
          icon: icon,
        );
      } else {
        await vm.updateSlider(
          slider.id,
          name: sliderName,
          min: sliderMin,
          max: sliderMax,
          labels: sliderLabels,
          color: colorHex(color),
          icon: icon,
        );
      }
    } on ArgumentError catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message?.toString() ?? '$error')),
        );
      }
    }
  }

  Future<void> _styleGroup(
    BuildContext context,
    SettingsViewModel vm,
    EntryGroup group,
  ) async {
    var icon = group.icon ?? 'Heart';
    var color = waymarkColor(group.color, waymarkPalette.first);
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text('Style ${group.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final selected = await showWaymarkIconPicker(
                      context,
                      selected: icon,
                    );
                    if (selected != null) setState(() => icon = selected);
                  },
                  icon: Icon(waymarkIcon(icon)),
                  label: Text('Icon: $icon'),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final value in waymarkPalette)
                      IconButton(
                        tooltip: colorHex(value),
                        onPressed: () => setState(() => color = value),
                        icon: Icon(
                          value == color ? Icons.check_circle : Icons.circle,
                          color: value,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (save == true) {
      await vm.styleGroup(group.id, color: colorHex(color), icon: icon);
    }
  }

  Future<void> _styleOption(
    BuildContext context,
    SettingsViewModel vm,
    GroupOption option,
  ) async {
    final controller = TextEditingController(text: option.name);
    var icon = option.icon ?? 'Heart';
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Edit activity'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: controller),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () async {
                    final selected = await showWaymarkIconPicker(
                      context,
                      selected: icon,
                    );
                    if (selected != null) setState(() => icon = selected);
                  },
                  icon: Icon(waymarkIcon(icon)),
                  label: Text('Icon: $icon'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final name = controller.text.trim();
    controller.dispose();
    if (save == true && name.isNotEmpty) {
      await vm.styleOption(option.id, name, icon);
    }
  }

  Future<void> _configurePin(BuildContext context, SettingsViewModel vm) async {
    final pin = await _pin(
      context,
      vm.pinEnabled ? 'Current PIN to remove' : 'New PIN',
    );
    if (!context.mounted || pin == null) return;
    if (vm.pinEnabled) {
      if (!await vm.removePin(pin) && context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Incorrect PIN.')));
      }
      return;
    }
    final confirm = await _pin(context, 'Confirm PIN');
    if (!context.mounted || confirm == null) return;
    if (confirm != pin) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('PINs do not match.')));
      }
      return;
    }
    await vm.setPin(pin);
  }

  List<Widget> _bio(BuildContext context, SettingsViewModel vm) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final birthday = _birthDate(vm.pref('bio_date_of_birth'), maximum: today);
    final gender = vm.pref('bio_gender');
    final standardGender = _genderChoices.contains(gender);
    final selectedGender = standardGender ? gender : 'Self-describe';

    return [
      _EditTile(
        key: const ValueKey('bio-name-tile'),
        title: 'Name',
        value: vm.pref('bio_name').isEmpty ? 'Not set' : vm.pref('bio_name'),
        onEdit: () async {
          final value = await _text(
            context,
            'Name',
            value: vm.pref('bio_name'),
          );
          if (value != null) await vm.set('bio_name', value);
        },
      ),
      WaymarkCard(
        padding: EdgeInsets.zero,
        child: ListTile(
          key: const ValueKey('bio-date-of-birth-tile'),
          title: const Text('Date of birth'),
          subtitle: Text(
            birthday == null
                ? 'Not set'
                : MaterialLocalizations.of(context).formatMediumDate(birthday),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (birthday != null)
                IconButton(
                  tooltip: 'Clear date of birth',
                  onPressed: () => vm.set('bio_date_of_birth', ''),
                  icon: const Icon(Icons.clear),
                ),
              const Icon(Icons.edit_outlined),
            ],
          ),
          onTap: () => _pickBirthDate(context, vm),
        ),
      ),
      WaymarkCard(
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: 'Gender',
            helperText: standardGender || gender.isEmpty ? null : gender,
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const ValueKey('bio-gender-dropdown'),
              isExpanded: true,
              value: selectedGender,
              items: [
                for (final value in _genderChoices)
                  DropdownMenuItem(
                    value: value,
                    child: Text(value.isEmpty ? 'Not set' : value),
                  ),
              ],
              onChanged: (value) async {
                if (value == null) return;
                if (value == 'Self-describe') {
                  final custom = await _text(
                    context,
                    'Describe your gender',
                    value: standardGender ? '' : gender,
                  );
                  if (custom != null && custom.isNotEmpty) {
                    await vm.set('bio_gender', custom);
                  }
                  return;
                }
                await vm.set('bio_gender', value);
              },
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _appearance(BuildContext context, SettingsViewModel vm) => [
    _Choice(
      vm: vm,
      keyName: 'mood_icon_set',
      label: 'Mood icons',
      values: const ['facial', 'weather', 'abstract'],
    ),
    _Switch(
      vm: vm,
      keyName: 'entry_mood_graph_enabled',
      label: 'Show daily mood graphs',
    ),
    _Switch(
      vm: vm,
      keyName: 'streak_enabled',
      label: 'Show streaks',
      onChanged: (value) async {
        await vm.set('streak_enabled', '$value');
        if (context.mounted) {
          await context.read<InsightsViewModel>().load();
        }
      },
    ),
    _Choice(
      vm: vm,
      keyName: 'theme',
      label: 'Theme',
      values: const ['light', 'dark', 'system'],
    ),
  ];

  List<Widget> _reminders(BuildContext context, SettingsViewModel vm) => [
    _Switch(
      vm: vm,
      keyName: 'reminder_enabled',
      label: 'Daily reminder',
      onChanged: vm.toggleReminder,
    ),
    _EditTile(
      title: 'Time',
      value: _reminderTime(vm.pref('reminder_time')).format(context),
      onEdit: () async {
        final value = await showTimePicker(
          context: context,
          initialTime: _reminderTime(vm.pref('reminder_time')),
        );
        if (value != null) {
          await vm.setReminderPreference(
            'reminder_time',
            _storedReminderTime(value),
          );
        }
      },
    ),
    _EditTile(
      title: 'Title',
      value: vm.pref('reminder_title'),
      onEdit: () async {
        final v = await _text(
          context,
          'Reminder title',
          value: vm.pref('reminder_title'),
        );
        if (v != null) {
          await vm.setReminderPreference('reminder_title', v);
        }
      },
    ),
    _EditTile(
      title: 'Body',
      value: vm.pref('reminder_body'),
      onEdit: () async {
        final v = await _text(
          context,
          'Reminder body',
          value: vm.pref('reminder_body'),
          lines: 3,
        );
        if (v != null) await vm.setReminderPreference('reminder_body', v);
      },
    ),
    if (vm.platformMessage != null) Text(vm.platformMessage!),
  ];

  List<Widget> _journal(BuildContext context, SettingsViewModel vm) => [
    _EditTile(
      title: 'Placeholder text',
      value: vm.pref('journal_placeholder_text'),
      onEdit: () async {
        final v = await _text(
          context,
          'Journal placeholder',
          value: vm.pref('journal_placeholder_text'),
          lines: 3,
        );
        if (v != null) await vm.set('journal_placeholder_text', v);
      },
    ),
  ];

  List<Widget> _prompts(BuildContext context, SettingsViewModel vm) => [
    for (final prompt in vm.prompts)
      WaymarkCard(
        padding: EdgeInsets.zero,
        child: _DeleteTile(
          title: prompt.question,
          onTap: () async {
            final v = await _text(
              context,
              'Edit prompt',
              value: prompt.question,
            );
            if (v != null) await vm.updatePrompt(prompt.id, v);
          },
          onDelete: () async {
            if (await _confirm(
              context,
              'Delete prompt',
              'Delete this reflection prompt?',
            )) {
              await vm.deletePrompt(prompt.id);
            }
          },
        ),
      ),
    FilledButton.icon(
      onPressed: () async {
        final q = await _text(context, 'New prompt');
        if (q?.isNotEmpty ?? false) await vm.addPrompt(q!);
      },
      icon: const Icon(Icons.add),
      label: const Text('Add prompt'),
    ),
  ];

  List<Widget> _groups(BuildContext context, SettingsViewModel vm) => [
    const SectionTitle('Activity groups'),
    for (final group in vm.groups)
      if (group.type == GroupType.category)
        WaymarkCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: waymarkColor(
                      group.color,
                      Theme.of(context).colorScheme.primary,
                    ).withValues(alpha: .16),
                    foregroundColor: waymarkColor(
                      group.color,
                      Theme.of(context).colorScheme.primary,
                    ),
                    child: Icon(waymarkIcon(group.icon)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      group.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Style ${group.name}',
                    onPressed: () => _styleGroup(context, vm, group),
                    icon: const Icon(Icons.palette_outlined),
                  ),
                ],
              ),
              for (final option in group.options)
                _DeleteTile(
                  title: option.name,
                  leading: Icon(
                    waymarkIcon(option.icon),
                    color: waymarkColor(
                      group.color,
                      Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  onTap: () => _styleOption(context, vm, option),
                  onDelete: () => vm.deleteOption(option.id),
                ),
              TextButton.icon(
                onPressed: () async {
                  final v = await _text(context, 'New activity');
                  if (v?.isNotEmpty ?? false) {
                    await vm.addOption(group.id, v!);
                  }
                },
                icon: const Icon(Icons.add),
                label: const Text('Add activity'),
              ),
            ],
          ),
        ),
    const SectionTitle('Custom sliders'),
    for (final slider in vm.groups)
      if (slider.type == GroupType.slider)
        WaymarkCard(
          padding: EdgeInsets.zero,
          child: ListTile(
            leading: Icon(
              waymarkIcon(slider.icon),
              color: waymarkColor(
                slider.color,
                Theme.of(context).colorScheme.primary,
              ),
            ),
            title: Text(slider.name),
            subtitle: Text(
              '${slider.sliderMin}–${slider.sliderMax}${slider.sliderLabels == null ? '' : ' · ${slider.sliderLabels!.join(' / ')}'}',
            ),
            onTap: () => _editSlider(context, vm, slider),
            trailing: IconButton(
              tooltip: 'Delete ${slider.name}',
              onPressed: () => vm.deleteSlider(slider.id),
              icon: const Icon(Icons.delete_outline),
            ),
          ),
        ),
    FilledButton.icon(
      onPressed: () => _editSlider(context, vm),
      icon: const Icon(Icons.add),
      label: const Text('Add custom slider'),
    ),
  ];

  List<Widget> _privacy(BuildContext context, SettingsViewModel vm) => [
    WaymarkCard(
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.lock_outline),
        title: const Text('PIN lock'),
        subtitle: Text(vm.pinEnabled ? 'On' : 'Off'),
        trailing: FilledButton.tonal(
          onPressed: () => _configurePin(context, vm),
          child: Text(vm.pinEnabled ? 'Remove' : 'Set PIN'),
        ),
      ),
    ),
  ];

  Future<void> _fileAction(
    BuildContext context,
    Future<String?> Function() action,
  ) async {
    try {
      final message = await action();
      if (message == null || !context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } on FormatException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message.toString())));
    } on Object {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('File operation failed. Please try again.'),
        ),
      );
    }
  }

  Future<String?> _importFile(
    BuildContext context,
    SettingsViewModel vm, {
    required String extension,
    required Future<void> Function(String) import,
  }) async {
    final reload = [
      context.read<TodayViewModel>().load,
      context.read<JournalViewModel>().load,
      context.read<GoalsViewModel>().load,
      context.read<InsightsViewModel>().load,
    ];
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: [extension],
    );
    if (result == null || !context.mounted) return null;
    await import(await result.files.single.xFile.readAsString());
    await Future.wait([for (final load in reload) load()]);
    return extension == 'json'
        ? 'Data-only JSON backup imported.'
        : 'Daylio data imported.';
  }

  Future<String?> _importArchive(
    BuildContext context,
    SettingsViewModel vm,
  ) async {
    final reload = [
      context.read<TodayViewModel>().load,
      context.read<JournalViewModel>().load,
      context.read<GoalsViewModel>().load,
      context.read<InsightsViewModel>().load,
    ];
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    if (result == null || !context.mounted) return null;
    await vm.importArchive(File(result.files.single.xFile.path));
    await Future.wait([for (final load in reload) load()]);
    return 'Full backup imported.';
  }

  List<Widget> _data(BuildContext context, SettingsViewModel vm) => [
    DataImportActions(
      onExport: () => _fileAction(context, () async {
        final archive = await vm.dependencies.archives.create();
        try {
          final fileName =
              'waymark-backup-${DateTime.now().millisecondsSinceEpoch}.zip';
          final String? destination;
          if (Platform.isAndroid || Platform.isIOS) {
            destination = await FilePicker.saveFile(
              fileName: fileName,
              type: FileType.custom,
              allowedExtensions: const ['zip'],
              bytes: await archive.readAsBytes(),
            );
          } else {
            destination = await FilePicker.saveFile(
              fileName: fileName,
              type: FileType.custom,
              allowedExtensions: const ['zip'],
            );
            if (destination != null) await archive.copy(destination);
          }
          return destination == null ? null : 'Full backup exported.';
        } finally {
          if (await archive.exists()) await archive.delete();
        }
      }),
      onArchiveImport: () =>
          _fileAction(context, () => _importArchive(context, vm)),
      onJsonImport: () => _fileAction(
        context,
        () => _importFile(
          context,
          vm,
          extension: 'json',
          import: vm.importBackupText,
        ),
      ),
      onDaylioImport: () => _fileAction(
        context,
        () => _importFile(
          context,
          vm,
          extension: 'csv',
          import: vm.importDaylioCsv,
        ),
      ),
    ),
  ];

  List<Widget> _dangerZone(BuildContext context, SettingsViewModel vm) => [
    _SettingsButtonGroup(
      color: Theme.of(context).colorScheme.errorContainer,
      children: [
        FilledButton.tonalIcon(
          onPressed: () async {
            if (await _confirm(
              context,
              'Delete setup',
              'Delete activities, groups, sliders, and linked selections?',
            )) {
              await vm.deleteGroupsAndActivities();
            }
          },
          icon: const Icon(Icons.delete_outline),
          label: const Text('Delete activities, groups & sliders'),
        ),
        FilledButton.icon(
          onPressed: () async {
            final today = context.read<TodayViewModel>();
            final journal = context.read<JournalViewModel>();
            final goals = context.read<GoalsViewModel>();
            final insights = context.read<InsightsViewModel>();
            if (await _confirm(
              context,
              'Delete all local data',
              'This deletes your entries, photos, settings, PIN, and reminders. Export first.',
            )) {
              final success = await vm.reset();
              if (!context.mounted) return;
              if (success) {
                await Future.wait([
                  today.load(),
                  journal.load(),
                  goals.load(),
                  insights.load(),
                ]);
              }
              if (!context.mounted) return;
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(vm.platformMessage!)));
            }
          },
          icon: const Icon(Icons.delete_forever),
          label: const Text('Delete all local data'),
        ),
      ],
    ),
  ];

  List<Widget> _support(BuildContext context, SettingsViewModel vm) => [
    const WaymarkCard(
      child: Text(
        "If you're going through a hard time, you don't have to go through it alone — directories like findahelpline.com can connect you with someone to talk to.",
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<SettingsViewModel>();
    final children = switch (sectionId) {
      'bio' => _bio(context, vm),
      'appearance' => _appearance(context, vm),
      'reminders' => _reminders(context, vm),
      'journal' => _journal(context, vm),
      'prompts' => _prompts(context, vm),
      'groups' => _groups(context, vm),
      'privacy' => _privacy(context, vm),
      'data' => _data(context, vm),
      'danger-zone' => _dangerZone(context, vm),
      'support' => _support(context, vm),
      _ => [
        const WaymarkCard(
          child: Text('That settings section could not be found.'),
        ),
      ],
    };
    return WaymarkScreen(
      title: titles[sectionId] ?? 'Settings',
      children: [
        for (var index = 0; index < children.length; index++) ...[
          children[index],
          if (index < children.length - 1) const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class DataImportActions extends StatefulWidget {
  const DataImportActions({
    super.key,
    required this.onExport,
    required this.onArchiveImport,
    required this.onJsonImport,
    required this.onDaylioImport,
  });

  final Future<void> Function() onExport;
  final Future<void> Function() onArchiveImport;
  final Future<void> Function() onJsonImport;
  final Future<void> Function() onDaylioImport;

  @override
  State<DataImportActions> createState() => _DataImportActionsState();
}

class _DataImportActionsState extends State<DataImportActions> {
  String? _status;

  Future<void> _run(String status, Future<void> Function() action) async {
    if (_status != null) return;
    setState(() => _status = status);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _status = null);
    }
  }

  @override
  Widget build(BuildContext context) => _SettingsButtonGroup(
    children: [
      FilledButton.icon(
        onPressed: _status == null
            ? () => _run('Exporting full backup…', widget.onExport)
            : null,
        icon: const Icon(Icons.upload_file),
        label: const Text('Export full backup (ZIP)'),
      ),
      FilledButton.tonalIcon(
        key: const ValueKey('archive-import-button'),
        onPressed: _status == null
            ? () => _run('Importing full backup…', widget.onArchiveImport)
            : null,
        icon: const Icon(Icons.folder_zip_outlined),
        label: const Text('Import full backup (ZIP)'),
      ),
      FilledButton.tonalIcon(
        key: const ValueKey('json-import-button'),
        onPressed: _status == null
            ? () => _run('Importing data-only JSON…', widget.onJsonImport)
            : null,
        icon: const Icon(Icons.download),
        label: const Text('Import data-only JSON'),
      ),
      FilledButton.tonalIcon(
        key: const ValueKey('daylio-import-button'),
        onPressed: _status == null
            ? () => _run('Importing Daylio CSV…', widget.onDaylioImport)
            : null,
        icon: const Icon(Icons.table_chart_outlined),
        label: const Text('Import Daylio CSV'),
      ),
      if (_status != null)
        Semantics(
          liveRegion: true,
          label: _status,
          child: Row(
            children: [
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(_status!)),
            ],
          ),
        ),
    ],
  );
}

class _SettingsButtonGroup extends StatelessWidget {
  const _SettingsButtonGroup({required this.children, this.color});

  final List<Widget> children;
  final Color? color;

  @override
  Widget build(BuildContext context) => WaymarkCard(
    color: color,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < children.length; index++) ...[
          if (index > 0) const SizedBox(height: 12),
          children[index],
        ],
      ],
    ),
  );
}

class _Switch extends StatelessWidget {
  const _Switch({
    required this.vm,
    required this.keyName,
    required this.label,
    this.onChanged,
  });
  final SettingsViewModel vm;
  final String keyName;
  final String label;
  final Future<void> Function(bool)? onChanged;

  @override
  Widget build(BuildContext context) => WaymarkCard(
    padding: EdgeInsets.zero,
    child: SwitchListTile.adaptive(
      title: Text(label),
      value: vm.pref(keyName) == 'true',
      onChanged: (value) =>
          onChanged == null ? vm.set(keyName, '$value') : onChanged!(value),
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.vm,
    required this.keyName,
    required this.label,
    required this.values,
  });
  final SettingsViewModel vm;
  final String keyName;
  final String label;
  final List<String> values;

  @override
  Widget build(BuildContext context) => WaymarkCard(
    child: DropdownButtonFormField<String>(
      initialValue: vm.pref(keyName),
      decoration: InputDecoration(labelText: label),
      items: [
        for (final value in values)
          DropdownMenuItem(value: value, child: Text(value)),
      ],
      onChanged: (value) {
        if (value != null) vm.set(keyName, value);
      },
    ),
  );
}

class _EditTile extends StatelessWidget {
  const _EditTile({
    super.key,
    required this.title,
    required this.value,
    required this.onEdit,
  });
  final String title;
  final String value;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => WaymarkCard(
    padding: EdgeInsets.zero,
    child: ListTile(
      title: Text(title),
      subtitle: Text(value),
      trailing: const Icon(Icons.edit_outlined),
      onTap: onEdit,
    ),
  );
}

class _DeleteTile extends StatelessWidget {
  const _DeleteTile({
    required this.title,
    this.leading,
    this.onTap,
    required this.onDelete,
  });
  final String title;
  final Widget? leading;
  final VoidCallback? onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: leading,
    title: Text(title),
    onTap: onTap,
    trailing: IconButton(
      tooltip: 'Delete',
      icon: const Icon(Icons.delete_outline),
      onPressed: onDelete,
    ),
  );
}
