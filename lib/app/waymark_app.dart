import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database/date_utils.dart';
import '../data/services/platform_services.dart';
import '../ui/core/waymark_theme.dart';
import '../ui/core/widgets.dart';
import '../ui/features/shell_screens.dart';
import '../ui/features/view_models.dart';
import 'app_dependencies.dart';

class WaymarkApp extends StatefulWidget {
  const WaymarkApp({
    super.key,
    required this.dependencies,
    this.themeMode,
    this.enablePinGate = true,
    this.loadOnStart = true,
  });

  final AppDependencies dependencies;
  final ThemeMode? themeMode;
  final bool enablePinGate;
  final bool loadOnStart;

  @override
  State<WaymarkApp> createState() => _WaymarkAppState();
}

class _WaymarkAppState extends State<WaymarkApp> {
  late final TodayViewModel today;
  late final JournalViewModel journal;
  late final GoalsViewModel goals;
  late final InsightsViewModel insights;
  late final SettingsViewModel settings;

  @override
  void initState() {
    super.initState();
    today = TodayViewModel(widget.dependencies);
    journal = JournalViewModel(widget.dependencies);
    goals = GoalsViewModel(widget.dependencies);
    insights = InsightsViewModel(widget.dependencies);
    settings = SettingsViewModel(widget.dependencies);
    if (widget.loadOnStart) _load();
  }

  Future<void> _load() async {
    await Future.wait([
      settings.load(),
      today.load(),
      journal.load(),
      goals.load(),
      insights.load(),
    ]);
  }

  @override
  void dispose() {
    today.dispose();
    journal.dispose();
    goals.dispose();
    insights.dispose();
    settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      Provider.value(value: widget.dependencies),
      ChangeNotifierProvider.value(value: today),
      ChangeNotifierProvider.value(value: journal),
      ChangeNotifierProvider.value(value: goals),
      ChangeNotifierProvider.value(value: insights),
      ChangeNotifierProvider.value(value: settings),
    ],
    child: _WaymarkMaterialApp(
      themeModeOverride: widget.themeMode,
      enablePinGate: widget.enablePinGate,
      loadOnStart: widget.loadOnStart,
    ),
  );
}

class _WaymarkMaterialApp extends StatelessWidget {
  const _WaymarkMaterialApp({
    this.themeModeOverride,
    required this.enablePinGate,
    required this.loadOnStart,
  });

  final ThemeMode? themeModeOverride;
  final bool enablePinGate;
  final bool loadOnStart;

  @override
  Widget build(BuildContext context) {
    final dependencies = context.read<AppDependencies>();
    final settings = context.watch<SettingsViewModel>();
    return MaterialApp(
      title: 'Waymark Mood',
      debugShowCheckedModeBanner: false,
      theme: WaymarkTheme.light,
      darkTheme: WaymarkTheme.dark,
      themeMode: themeModeOverride ?? settings.themeMode,
      builder: (context, child) {
        final background = _DynamicMoodBackground(child: child!);
        return enablePinGate
            ? _PinLockGate(service: dependencies.pin, child: background)
            : background;
      },
      routes: {
        '/': (_) => const AppShell(),
        '/editor': (context) {
          final arguments = ModalRoute.of(context)?.settings.arguments;
          return ChangeNotifierProvider(
            create: (_) {
              final viewModel = EditorViewModel(
                dependencies,
                initialDateKey: arguments is String ? arguments : null,
              );
              if (loadOnStart) viewModel.load();
              return viewModel;
            },
            child: const EntryEditorScreen(),
          );
        },
      },
    );
  }
}

class _DynamicMoodBackground extends StatelessWidget {
  const _DynamicMoodBackground({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final today = context.watch<TodayViewModel>();
    final settings = context.watch<SettingsViewModel>();
    final enabled = settings.pref('today_mood_background_enabled') != 'false';
    final score = enabled ? today.todayEntry?.moodScore : null;
    final base = Theme.of(context).scaffoldBackgroundColor;
    final moodColor = score != null && score >= 1 && score <= 5
        ? context.waymarkColors.moods[score - 1]
        : null;
    final tint = moodColor == null
        ? base
        : Color.alphaBlend(moodColor.withValues(alpha: 0.12), base);

    return AnimatedContainer(
      key: const ValueKey('dynamic-mood-background'),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [tint, base],
        ),
      ),
      child: child,
    );
  }
}

class _PinLockGate extends StatefulWidget {
  const _PinLockGate({required this.service, required this.child});

  final PinService service;
  final Widget child;

  @override
  State<_PinLockGate> createState() => _PinLockGateState();
}

class _PinLockGateState extends State<_PinLockGate>
    with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _retryGuard = PinRetryGuard();
  bool _checking = true;
  bool _locked = false;
  String? _error;
  Timer? _retryTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkInitialLock();
  }

  Future<void> _checkInitialLock() async {
    try {
      _locked = await widget.service.enabled;
    } on Object {
      _locked = false;
    }
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _lockIfEnabled() async {
    try {
      if (await widget.service.enabled && mounted) {
        setState(() {
          _locked = true;
          _controller.clear();
          _error = null;
        });
      }
    } on Object {
      // Secure storage failure must not trap the user outside the app.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _lockIfEnabled();
    }
  }

  Future<void> _unlock() async {
    if (_retryGuard.locked) return;
    final success = await widget.service.verify(_controller.text);
    _retryGuard.record(success);
    if (!mounted) return;
    if (success) {
      setState(() {
        _locked = false;
        _error = null;
        _controller.clear();
      });
      return;
    }
    setState(() {
      _controller.clear();
      _error = _retryGuard.locked
          ? 'Too many attempts. Try again shortly.'
          : 'That PIN was not right.';
    });
    if (_retryGuard.locked) {
      _retryTimer?.cancel();
      _retryTimer = Timer(
        _retryGuard.lockedUntil!.difference(DateTime.now()),
        () {
          if (mounted) setState(() => _error = null);
        },
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!_locked) return widget.child;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.lock_outline,
                    size: 56,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Unlock Waymark',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _controller,
                    autofocus: true,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    onSubmitted: (_) => _unlock(),
                    decoration: InputDecoration(
                      labelText: 'PIN',
                      errorText: _error,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _retryGuard.locked ? null : _unlock,
                    child: const Text('Unlock'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin {
  var _index = 0;
  var _transitionDirection = 1;
  late final AnimationController _pageTransition;
  late final Animation<double> _pageTransitionCurve;

  @override
  void initState() {
    super.initState();
    _pageTransition = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      value: 1,
    );
    _pageTransitionCurve = CurvedAnimation(
      parent: _pageTransition,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _pageTransition.dispose();
    super.dispose();
  }

  static const _screens = [
    TodayScreen(),
    JournalScreen(),
    InsightsScreen(),
    GoalsScreen(),
    SettingsScreen(),
  ];
  static const _destinations = [
    NavigationDestination(
      icon: Icon(Icons.today_outlined),
      selectedIcon: Icon(Icons.today),
      label: 'Home',
    ),
    NavigationDestination(
      icon: Icon(Icons.menu_book_outlined),
      selectedIcon: Icon(Icons.menu_book),
      label: 'Journal',
    ),
    NavigationDestination(
      icon: Icon(Icons.insights_outlined),
      selectedIcon: Icon(Icons.insights),
      label: 'Insights',
    ),
    NavigationDestination(
      icon: Icon(Icons.flag_outlined),
      selectedIcon: Icon(Icons.flag),
      label: 'Goals',
    ),
    NavigationDestination(
      icon: Icon(Icons.settings_outlined),
      selectedIcon: Icon(Icons.settings),
      label: 'Settings',
    ),
  ];

  void _selectPage(int value, {bool animate = false, int direction = 1}) {
    if (value == _index || value < 0 || value >= _screens.length) return;
    setState(() {
      _index = value;
      _transitionDirection = direction;
    });
    if (animate && !MediaQuery.disableAnimationsOf(context)) {
      _pageTransition.forward(from: 0);
    } else {
      _pageTransition.value = 1;
    }
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 300) return;
    final direction = velocity < 0 ? 1 : -1;
    _selectPage(_index + direction, animate: true, direction: direction);
  }

  void _openEditor(String date) =>
      Navigator.pushNamed(context, '/editor', arguments: date);

  Future<void> _showNewWaymarkActions() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Add a waymark',
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.today_outlined),
              title: const Text('Today'),
              onTap: () {
                Navigator.pop(sheetContext);
                _openEditor(todayKey());
              },
            ),
            ListTile(
              leading: const Icon(Icons.history),
              title: const Text('Yesterday'),
              onTap: () {
                Navigator.pop(sheetContext);
                _openEditor(addDays(todayKey(), -1));
              },
            ),
            const Divider(),
            Text(
              'Quick mood log',
              style: Theme.of(sheetContext).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            MoodPicker(
              value: context.read<TodayViewModel>().todayEntry?.moodScore ?? 3,
              iconSet: context.read<SettingsViewModel>().pref('mood_icon_set'),
              onChanged: (score) {
                final today = context.read<TodayViewModel>();
                Navigator.pop(sheetContext);
                unawaited(today.logMood(score));
              },
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 840;
      final content = AnimatedBuilder(
        animation: _pageTransitionCurve,
        child: GestureDetector(
          key: const ValueKey('primary-page-gesture-area'),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragEnd: _handleHorizontalDragEnd,
          child: IndexedStack(index: _index, children: _screens),
        ),
        builder: (context, child) => FractionalTranslation(
          key: const ValueKey('primary-page-transition'),
          translation: Offset(
            _transitionDirection * .04 * (1 - _pageTransitionCurve.value),
            0,
          ),
          child: child,
        ),
      );
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: wide
            ? Row(
                children: [
                  SafeArea(
                    child: NavigationRail(
                      extended: constraints.maxWidth >= 1100,
                      selectedIndex: _index,
                      onDestinationSelected: _selectPage,
                      labelType: constraints.maxWidth >= 1100
                          ? NavigationRailLabelType.none
                          : NavigationRailLabelType.all,
                      destinations: [
                        for (final destination in _destinations)
                          NavigationRailDestination(
                            icon: destination.icon,
                            selectedIcon: destination.selectedIcon,
                            label: Text(destination.label),
                          ),
                      ],
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: content),
                ],
              )
            : content,
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: _index,
                destinations: _destinations,
                onDestinationSelected: _selectPage,
              ),
        floatingActionButton: _index == 0
            ? FloatingActionButton(
                onPressed: () => _openEditor(todayKey()),
                tooltip: 'New entry',
                child: InkWell(
                  onTap: () => _openEditor(todayKey()),
                  onLongPress: _showNewWaymarkActions,
                  customBorder: const CircleBorder(),
                  child: const SizedBox.expand(child: Icon(Icons.add)),
                ),
              )
            : null,
      );
    },
  );
}
