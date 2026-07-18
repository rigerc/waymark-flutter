import 'package:flutter/material.dart';

import '../../app/constants.dart';
import '../../data/services/platform_services.dart';
import 'visual_assets.dart';
import 'waymark_theme.dart';

class WaymarkScreen extends StatelessWidget {
  const WaymarkScreen({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    this.actions = const [],
    this.showHeader = true,
    this.paddingBottom = 112,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final List<Widget> actions;
  final bool showHeader;
  final double paddingBottom;

  @override
  Widget build(BuildContext context) {
    final content = <Widget>[
      if (subtitle != null) ...[
        Text(
          subtitle!,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),
      ],
      ...children,
      SizedBox(height: paddingBottom),
    ];
    final horizontalPadding = MediaQuery.sizeOf(context).width >= 700
        ? 24.0
        : 16.0;
    return SafeArea(
      child: Material(
        color: Colors.transparent,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            if (showHeader &&
                (ModalRoute.of(context)?.isFirst == false ||
                    actions.isNotEmpty))
              SliverAppBar.large(
                title: Text(title),
                actions: actions,
                expandedHeight: 176,
                toolbarHeight: 72,
                titleSpacing: 24,
                backgroundColor: WidgetStateColor.resolveWith(
                  (states) => states.contains(WidgetState.scrolledUnder)
                      ? Theme.of(context).colorScheme.surface
                      : Colors.transparent,
                ),
                surfaceTintColor: Colors.transparent,
              ),
            SliverList.builder(
              itemCount: content.length,
              itemBuilder: (context, index) => Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPadding,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: content[index],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class WaymarkCard extends StatelessWidget {
  const WaymarkCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.color,
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final content = Card(
      color: color,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
    return semanticLabel == null
        ? content
        : Semantics(
            container: true,
            label: semanticLabel,
            button: onTap != null,
            child: content,
          );
  }
}

Future<String?> showWaymarkIconPicker(
  BuildContext context, {
  required String selected,
}) => showDialog<String>(
  context: context,
  builder: (_) => WaymarkIconPickerDialog(selected: selected),
);

class WaymarkIconPickerDialog extends StatefulWidget {
  const WaymarkIconPickerDialog({super.key, required this.selected});

  final String selected;

  @override
  State<WaymarkIconPickerDialog> createState() =>
      _WaymarkIconPickerDialogState();
}

class _WaymarkIconPickerDialogState extends State<WaymarkIconPickerDialog> {
  final _search = TextEditingController();
  var _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icons = waymarkIcons.entries
        .where(
          (entry) =>
              entry.key.toLowerCase().contains(_query.trim().toLowerCase()),
        )
        .toList();
    return AlertDialog(
      title: const Text('Choose an icon'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .65,
          child: Column(
            children: [
              TextField(
                key: const ValueKey('icon-search-field'),
                controller: _search,
                autofocus: true,
                onChanged: (value) => setState(() => _query = value),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Search icons',
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: icons.isEmpty
                    ? Center(
                        child: Text(
                          'No icons match “${_query.trim()}”.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    : GridView.builder(
                        itemCount: icons.length,
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 112,
                              mainAxisExtent: 92,
                              crossAxisSpacing: 8,
                              mainAxisSpacing: 8,
                            ),
                        itemBuilder: (context, index) {
                          final entry = icons[index];
                          final selected = entry.key == widget.selected;
                          return Semantics(
                            button: true,
                            selected: selected,
                            label: entry.key,
                            child: Tooltip(
                              message: entry.key,
                              child: Card(
                                color: selected
                                    ? Theme.of(
                                        context,
                                      ).colorScheme.primaryContainer
                                    : null,
                                child: InkWell(
                                  onTap: () =>
                                      Navigator.pop(context, entry.key),
                                  borderRadius: BorderRadius.circular(12),
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(entry.value, size: 28),
                                        const SizedBox(height: 6),
                                        Text(
                                          entry.key,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.labelSmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.label, {super.key, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 28, 4, 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label.toUpperCase(),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              letterSpacing: 1.2,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class MoodPicker extends StatelessWidget {
  const MoodPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.iconSet = 'facial',
  });

  final int value;
  final ValueChanged<int> onChanged;
  final String iconSet;

  @override
  Widget build(BuildContext context) {
    final colors = context.waymarkColors.moods;
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < moods.length; i++)
            Semantics(
              button: true,
              selected: value == moods[i].score,
              label: '${moods[i].label} mood, ${moods[i].score} of 5',
              child: Tooltip(
                message: moods[i].label,
                child: InkResponse(
                  onTap: () {
                    hapticSelection();
                    onChanged(moods[i].score);
                  },
                  radius: 28,
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 160),
                    width: constraints.maxWidth < 360 ? 48 : 54,
                    height: constraints.maxWidth < 360 ? 48 : 54,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: value == moods[i].score
                          ? colors[i]
                          : colors[i].withValues(alpha: 0.12),
                      border: Border.all(
                        color: colors[i],
                        width: value == moods[i].score ? 3 : 1,
                      ),
                    ),
                    child: Icon(
                      moodIcon(iconSet, moods[i].score),
                      color: value == moods[i].score
                          ? waymarkForeground(colors[i])
                          : colors[i],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36),
    child: Column(
      children: [
        Icon(icon, size: 44, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 16),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        if (action != null) ...[const SizedBox(height: 20), action!],
      ],
    ),
  );
}
