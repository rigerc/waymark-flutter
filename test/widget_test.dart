import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:waymark/app/app_dependencies.dart';
import 'package:waymark/app/waymark_app.dart';
import 'package:waymark/data/database/app_database.dart';
import 'package:waymark/data/database/date_utils.dart';
import 'package:waymark/data/repositories/entry_repository.dart';
import 'package:waymark/domain/models/models.dart';
import 'package:waymark/ui/core/previews.dart';
import 'package:waymark/ui/core/visual_assets.dart';
import 'package:waymark/ui/core/waymark_theme.dart';
import 'package:waymark/ui/core/widgets.dart';
import 'package:waymark/ui/features/shell_screens.dart';
import 'package:waymark/ui/features/view_models.dart';

class _BackGestureRobot {
  _BackGestureRobot(this.tester);

  final WidgetTester tester;
  late BuildContext _rootContext;
  late StateSetter _rebuildRoot;
  var _rootBuildCount = 0;
  TestGesture? _gesture;

  Finder get _rootContent => find.text('Root content', skipOffstage: false);

  Future<void> pumpRoot() => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: TargetPlatform.iOS),
      home: StatefulBuilder(
        builder: (context, setState) {
          _rootContext = context;
          _rebuildRoot = setState;
          _rootBuildCount++;
          return WaymarkScreen(
            title: 'Root',
            children: const [Text('Root content')],
          );
        },
      ),
    ),
  );

  double get rootContentTop => tester.getTopLeft(_rootContent).dy;

  Future<void> pushChild() async {
    late PageRoute<void> route;
    route = PageRouteBuilder<void>(
      opaque: false,
      pageBuilder: (_, _, _) => const WaymarkScreen(
        title: 'Child',
        children: [Text('Child content')],
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          CupertinoRouteTransitionMixin.buildPageTransitions(
            route,
            context,
            animation,
            secondaryAnimation,
            child,
          ),
    );
    unawaited(Navigator.of(_rootContext).push(route));
    await tester.pumpAndSettle();
  }

  void expectOnlyChildHasHeader() {
    expect(find.byType(SliverAppBar, skipOffstage: false), findsOneWidget);
  }

  Future<void> rebuildRoot() async {
    expect(Navigator.canPop(_rootContext), isTrue);
    final previousBuildCount = _rootBuildCount;
    _rebuildRoot(() {});
    await tester.pump();
    expect(_rootBuildCount, greaterThan(previousBuildCount));
  }

  Future<void> partiallyRevealRoot() async {
    _gesture = await tester.startGesture(const Offset(5, 300));
    await _gesture?.moveBy(const Offset(160, 0));
    await tester.pump();
  }

  void expectRootContentTop(double expected) {
    expect(rootContentTop, expected);
  }

  Future<void> cancelBackGesture() async {
    await _gesture?.moveBy(const Offset(-160, 0));
    await _gesture?.up();
    await tester.pumpAndSettle();
    _gesture = null;
  }

  void expectChildVisible() {
    expect(find.text('Child content'), findsOneWidget);
  }

  Future<void> completeBackGesture() async {
    await tester.flingFrom(const Offset(5, 300), const Offset(500, 0), 1000);
    await tester.pumpAndSettle();
  }

  void expectRootVisibleAt(double expected) {
    expect(find.text('Child content'), findsNothing);
    expect(find.text('Root content'), findsOneWidget);
    expect(rootContentTop, expected);
  }
}

class _BlockingInsightsViewModel extends InsightsViewModel {
  _BlockingInsightsViewModel(super.dependencies);

  final _refresh = Completer<void>();
  var refreshStarted = false;

  @override
  Future<void> load() {
    refreshStarted = true;
    return _refresh.future;
  }

  void finishRefresh() {
    if (!_refresh.isCompleted) _refresh.complete();
  }
}

void main() {
  late String seeds;

  setUpAll(() async {
    sqfliteFfiInit();
    FlutterSecureStorage.setMockInitialValues({});
    seeds = await File('assets/data/default_groups.json').readAsString();
  });

  Future<AppDependencies> dependencies() async => AppDependencies.forDatabase(
    await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
      defaultGroupsJson: seeds,
    ),
  );

  Future<AppDependencies> pumpApp(
    WidgetTester tester, {
    ThemeMode? themeMode,
  }) async {
    final appDependencies = (await tester.runAsync(dependencies))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(appDependencies.database.close);
    });
    await tester.pumpWidget(
      WaymarkApp(
        dependencies: appDependencies,
        themeMode: themeMode,
        enablePinGate: false,
        loadOnStart: false,
      ),
    );
    final context = tester.element(find.byType(TodayScreen));
    await tester.runAsync(() async {
      await context.read<SettingsViewModel>().load();
      await context.read<TodayViewModel>().load();
      await context.read<JournalViewModel>().load();
      await context.read<GoalsViewModel>().load();
      await context.read<InsightsViewModel>().load();
    });
    await tester.pump();
    return appDependencies;
  }

  test('starts all view-model loads concurrently', () async {
    final source = await File('lib/app/waymark_app.dart').readAsString();

    expect(source, contains('await Future.wait(['));
  });

  testWidgets('renders all primary redesigned shells', (tester) async {
    await pumpApp(tester, themeMode: ThemeMode.light);

    for (final destination in <IconData, String>{
      Icons.today: 'How are you feeling?',
      Icons.menu_book_outlined: 'Search your words',
      Icons.insights_outlined: 'No statistics available',
      Icons.flag_outlined: 'Gentle intentions, measured one week at a time.',
      Icons.settings_outlined: 'Choose a section to customize Waymark.',
    }.entries) {
      await tester.tap(find.byIcon(destination.key).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(destination.value), findsOneWidget);
    }
    expect(
      find.text('A private record of days worth remembering.'),
      findsNothing,
    );
    expect(find.text('Patterns, not judgments.'), findsNothing);
  });

  testWidgets('Home labels compact and wide primary navigation', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final size in [const Size(390, 900), const Size(900, 900)]) {
      await tester.pumpWidget(const SizedBox());
      tester.view.physicalSize = size;
      await pumpApp(tester);

      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Today'), findsNothing);
      expect(find.text('How are you feeling?'), findsOneWidget);
      expect(find.byType(SliverAppBar), findsNothing);
    }
  });

  testWidgets(
    'goals aligns with primary page content at phone and wide widths',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final size in [const Size(390, 900), const Size(1200, 900)]) {
        await tester.pumpWidget(const SizedBox());
        tester.view.physicalSize = size;
        await pumpApp(tester);
        await tester.tap(find.byIcon(Icons.flag_outlined).last);
        await tester.pumpAndSettle();

        expect(find.byType(SliverAppBar), findsNothing);
        expect(
          find.text('Gentle intentions, measured one week at a time.'),
          findsOneWidget,
        );
        expect(find.widgetWithText(FilledButton, 'Add a goal'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('horizontal swipes navigate primary pages', (tester) async {
    await pumpApp(tester);
    final gestureArea = find.byKey(const ValueKey('primary-page-gesture-area'));
    FractionalTranslation transition() =>
        tester.widget(find.byKey(const ValueKey('primary-page-transition')));
    expect(
      find.ancestor(of: gestureArea, matching: find.byType(Opacity)),
      findsNothing,
    );

    await tester.flingFrom(
      tester.getTopLeft(gestureArea) + const Offset(40, 80),
      const Offset(500, 0),
      1000,
    );
    await tester.pump();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(transition().translation.dx, 0);

    await tester.flingFrom(
      tester.getTopLeft(gestureArea) + const Offset(40, 80),
      const Offset(-500, 0),
      1000,
    );
    await tester.pump();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    expect(transition().translation.dx, greaterThan(0));
    await tester.pumpAndSettle();
    expect(transition().translation.dx, 0);

    await tester.flingFrom(
      tester.getTopLeft(gestureArea) + const Offset(40, 80),
      const Offset(500, 0),
      1000,
    );
    await tester.pump();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(transition().translation.dx, lessThan(0));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.insights_outlined).last);
    await tester.pump();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
    expect(transition().translation.dx, 0);
  });

  testWidgets('page swipe transition respects reduced motion', (tester) async {
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await pumpApp(tester);
    final gestureArea = find.byKey(const ValueKey('primary-page-gesture-area'));

    await tester.flingFrom(
      tester.getTopLeft(gestureArea) + const Offset(40, 80),
      const Offset(-500, 0),
      1000,
    );
    await tester.pump();

    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    expect(
      tester
          .widget<FractionalTranslation>(
            find.byKey(const ValueKey('primary-page-transition')),
          )
          .translation
          .dx,
      0,
    );
  });

  testWidgets('interactive back gesture keeps underlying layout stable', (
    tester,
  ) async {
    final robot = _BackGestureRobot(tester);

    await robot.pumpRoot();
    expect(find.byType(SliverAppBar), findsNothing);
    final rootContentTop = robot.rootContentTop;
    await robot.pushChild();

    await robot.rebuildRoot();
    robot.expectOnlyChildHasHeader();
    robot.expectRootContentTop(rootContentTop);
    await robot.partiallyRevealRoot();
    robot.expectOnlyChildHasHeader();
    robot.expectRootContentTop(rootContentTop);
    await robot.cancelBackGesture();
    robot.expectChildVisible();
    await robot.completeBackGesture();
    robot.expectRootVisibleAt(rootContentTop);
    expect(tester.takeException(), isNull);
  });

  testWidgets('waymark screens build large content lazily', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: WaymarkTheme.light,
        home: WaymarkScreen(
          title: 'Large list',
          children: List.generate(
            100,
            (index) => SizedBox(height: 100, child: Text('Lazy item $index')),
          ),
        ),
      ),
    );

    expect(find.text('Lazy item 99'), findsNothing);
    await tester.scrollUntilVisible(find.text('Lazy item 99'), 500);
    expect(find.text('Lazy item 99'), findsOneWidget);
  });

  testWidgets('journal navigates entries month by month', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final appDependencies = (await tester.runAsync(dependencies))!;
    await tester.runAsync(() async {
      await appDependencies.entries.save(
        const EntryInput(dateKey: '2026-06-20', title: 'Late June'),
      );
      await appDependencies.entries.save(
        const EntryInput(dateKey: '2026-06-02', title: 'Early June'),
      );
      await appDependencies.entries.save(
        const EntryInput(dateKey: '2026-05-10', title: 'May entry'),
      );
    });
    final journal = JournalViewModel(
      appDependencies,
      now: DateTime(2026, 7, 14),
    );
    await tester.runAsync(journal.load);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: journal,
        child: MaterialApp(
          theme: WaymarkTheme.light,
          home: const JournalScreen(),
        ),
      ),
    );

    expect(find.text('July 2026'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.chevron_right),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.byTooltip('Previous month'));
    await tester.runAsync(() async {
      while (journal.loading) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();
    expect(find.text('June 2026'), findsOneWidget);
    expect(find.text('Late June'), findsOneWidget);
    expect(find.text('Early June'), findsOneWidget);
    expect(find.text('May entry'), findsNothing);

    await tester.tap(find.byTooltip('Previous month'));
    await tester.runAsync(() async {
      while (journal.loading) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();
    expect(find.text('May 2026'), findsOneWidget);
    expect(find.text('May entry'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    journal.dispose();
    await tester.runAsync(appDependencies.database.close);
  });

  testWidgets('insights navigate all analytics month by month', (tester) async {
    final appDependencies = (await tester.runAsync(dependencies))!;
    final entries = EntryRepository(appDependencies.database);
    await tester.runAsync(
      () => appDependencies.settings.setPreference('mood_icon_set', 'abstract'),
    );
    for (final record in <(String, int)>[
      ('2026-07-10', 5),
      ('2026-06-20', 2),
      ('2026-06-02', 4),
    ]) {
      await tester.runAsync(
        () =>
            entries.save(EntryInput(dateKey: record.$1, moodScore: record.$2)),
      );
    }
    final insights = InsightsViewModel(
      appDependencies,
      now: DateTime(2026, 7, 14),
    );
    await tester.runAsync(
      () => insights.load().timeout(const Duration(seconds: 5)),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: insights,
        child: MaterialApp(
          theme: WaymarkTheme.light,
          home: const InsightsScreen(),
        ),
      ),
    );

    expect(find.text('July 2026'), findsWidgets);
    expect(insights.overview.totalEntries, 1);
    expect(find.text('Most logged mood'), findsOneWidget);
    expect(find.text('Glowing'), findsWidgets);
    expect(find.byIcon(Icons.keyboard_double_arrow_down), findsOneWidget);
    expect(find.byIcon(Icons.sentiment_very_dissatisfied), findsNothing);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.chevron_right),
          )
          .onPressed,
      isNull,
    );
    await tester.scrollUntilVisible(find.text('MOOD DISTRIBUTION'), 500);
    expect(find.byType(PieChart), findsOneWidget);
    final pie = tester.widget<PieChart>(find.byType(PieChart));
    for (final section in pie.data.sections) {
      expect(section.titleStyle?.color, waymarkForeground(section.color));
    }
    expect(
      find.bySemanticsLabel(
        'Mood distribution with 1 entries. Heavy: 0, Low: 0, Steady: 0, Bright: 0, Glowing: 1',
      ),
      findsOneWidget,
    );
    await tester.runAsync(
      () => insights.previousMonth().timeout(const Duration(seconds: 5)),
    );
    await tester.pump();

    expect(find.text('June 2026'), findsWidgets);
    expect(insights.overview.totalEntries, 2);
    expect(insights.overview.averageMood, 3);
    expect(insights.trend, hasLength(30));
    expect(insights.monthly.single.month, '2026-06');
    expect(insights.distribution[2], 1);
    expect(insights.distribution[4], 1);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: insights,
        child: MaterialApp(
          key: UniqueKey(),
          theme: WaymarkTheme.light,
          home: const InsightsScreen(),
        ),
      ),
    );
    expect(find.text('Low / Bright'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('MOOD DISTRIBUTION'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.bySemanticsLabel(
        'Mood distribution with 2 entries. Heavy: 0, Low: 1, Steady: 0, Bright: 1, Glowing: 0',
      ),
      findsOneWidget,
    );
    final calendar = find.bySemanticsLabel('Mood calendar for June 2026');
    await tester.scrollUntilVisible(
      calendar,
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(calendar, findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: insights,
        child: MaterialApp(
          key: UniqueKey(),
          theme: WaymarkTheme.dark,
          home: const InsightsScreen(),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('MOOD DISTRIBUTION'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(PieChart), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    insights.dispose();
    await tester.runAsync(appDependencies.database.close);
  });

  testWidgets('mood distribution handles entries without mood data', (
    tester,
  ) async {
    final appDependencies = (await tester.runAsync(dependencies))!;
    await tester.runAsync(
      () => appDependencies.entries.save(
        const EntryInput(dateKey: '2026-07-10', title: 'Journal only'),
      ),
    );
    final insights = InsightsViewModel(
      appDependencies,
      now: DateTime(2026, 7, 14),
    );
    await tester.runAsync(insights.load);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: insights,
        child: MaterialApp(
          theme: WaymarkTheme.dark,
          home: const InsightsScreen(),
        ),
      ),
    );
    expect(find.text('Most logged mood'), findsOneWidget);
    expect(find.text('—'), findsWidgets);
    await tester.scrollUntilVisible(find.text('MOOD DISTRIBUTION'), 500);

    expect(find.text('No mood data for this month.'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Mood distribution: no mood data',
      ),
      findsOneWidget,
    );
    expect(find.byType(PieChart), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    insights.dispose();
    await tester.runAsync(appDependencies.database.close);
  });

  testWidgets('Home and Journal omit page and sticky headers', (tester) async {
    await pumpApp(tester, themeMode: ThemeMode.light);

    expect(find.byType(SliverAppBar), findsNothing);
    expect(find.text('Waymark'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/images/signpost-icon.png',
      ),
      findsNothing,
    );
    expect(
      find.textContaining(RegExp(r'^[A-Z][a-z]+, [A-Z][a-z]+ \d{1,2}$')),
      findsNothing,
    );

    await tester.tap(find.byIcon(Icons.menu_book_outlined).last);
    await tester.pump();
    expect(find.byType(SliverAppBar), findsNothing);
    expect(find.text('Journal'), findsOneWidget);
  });

  testWidgets('Home card shows stored weather and health context', (
    tester,
  ) async {
    final appDependencies = await pumpApp(tester, themeMode: ThemeMode.light);
    await tester.runAsync(
      () => appDependencies.entries.save(
        EntryInput(
          dateKey: todayKey(),
          title: 'Stored context',
          moodScore: 4,
          weatherTempC: 21,
          weatherCode: 0,
          weatherCondition: 'Clear',
          health: const HealthSummary(
            steps: 8420,
            activeCalories: 356,
            distanceMeters: 6100,
            workouts: 1,
          ),
        ),
      ),
    );
    final context = tester.element(find.byType(TodayScreen));
    await tester.runAsync(context.read<TodayViewModel>().load);
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Stored context'), 500);

    expect(find.text('21°C · Clear'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_outlined), findsOneWidget);
    expect(find.text('8420 steps'), findsOneWidget);
    expect(find.text('356 kcal'), findsOneWidget);
    expect(find.text('6.1 km'), findsOneWidget);
    expect(find.text('1 workout'), findsOneWidget);
  });

  testWidgets('Home exposes accessible quick-mood save status', (tester) async {
    final appDependencies = (await tester.runAsync(dependencies))!;
    final today = TodayViewModel(appDependencies)
      ..loggingMood = true
      ..moodLogMessage = 'Saving mood…';
    final goals = GoalsViewModel(appDependencies);
    final settings = SettingsViewModel(appDependencies);
    addTearDown(() async {
      today.dispose();
      goals.dispose();
      settings.dispose();
      await tester.runAsync(appDependencies.database.close);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider.value(value: appDependencies),
          ChangeNotifierProvider.value(value: today),
          ChangeNotifierProvider.value(value: goals),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MaterialApp(
          theme: WaymarkTheme.light,
          home: const TodayScreen(),
        ),
      ),
    );

    expect(find.text('Saving mood…'), findsNWidgets(2));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Saving mood…'),
          )
          .onPressed,
      isNull,
    );
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
      findsOneWidget,
    );

    today
      ..loggingMood = false
      ..moodLogMessage = 'Mood saved.'
      ..notifyListeners();
    await tester.pump();
    expect(find.text('Mood saved.'), findsOneWidget);
    expect(find.text('Log this mood'), findsOneWidget);
  });

  testWidgets('seven-day recap excludes older entries and dismisses', (
    tester,
  ) async {
    final appDependencies = await pumpApp(tester, themeMode: ThemeMode.light);
    final entries = EntryRepository(appDependencies.database);
    final today = todayKey();
    final context = tester.element(find.byType(TodayScreen));
    await tester.runAsync(() async {
      await entries.save(
        EntryInput(dateKey: addDays(today, -30), moodScore: 1),
      );
      await entries.save(EntryInput(dateKey: addDays(today, -1), moodScore: 3));
      await entries.save(EntryInput(dateKey: today, moodScore: 5));
      await context.read<TodayViewModel>().load();
    });
    await tester.pump();

    expect(find.byType(SliverAppBar), findsNothing);
    expect(find.text('LAST 7 DAYS'), findsOneWidget);
    expect(
      find.text(
        'You checked in 2 times in the last 7 days and your average mood was 4.0.',
      ),
      findsOneWidget,
    );
    final dismiss = find.byTooltip('Dismiss weekly recap');
    await tester.scrollUntilVisible(dismiss, 200);
    await tester.tap(dismiss);
    await tester.pump();

    expect(find.text('LAST 7 DAYS'), findsNothing);
    expect(find.bySemanticsLabel('Weekly recap'), findsNothing);
  });

  testWidgets('expanded icon catalog preserves stable keys and renders', (
    tester,
  ) async {
    const legacyKeys = [
      'Heart',
      'Smile',
      'Sparkles',
      'Leaf',
      'Sun',
      'Trophy',
      'Moon',
      'Cloud',
      'CloudRain',
      'Wind',
      'Flame',
      'Dumbbell',
      'Footprints',
      'Bike',
      'Users',
      'Home',
      'MessageCircle',
      'Coffee',
      'Briefcase',
      'BookOpen',
      'Clock',
      'Utensils',
      'Apple',
      'Droplets',
      'Brain',
      'Notebook',
      'Shield',
      'Tv',
      'Film',
      'Gamepad2',
      'Music',
      'Globe',
      'Palette',
      'Pencil',
      'Camera',
      'TreePine',
      'Car',
      'ShoppingBag',
      'Zap',
      'Target',
    ];

    expect(waymarkIcons.keys.take(legacyKeys.length), legacyKeys);
    expect(waymarkIcons.length, greaterThanOrEqualTo(120));
    expect(waymarkIcon('Hiking'), Icons.hiking);
    expect(waymarkIcon('Pets'), Icons.pets_outlined);
    expect(waymarkIcon('School'), Icons.school_outlined);
    expect(waymarkIcon('unknown'), Icons.circle_outlined);
    expect(waymarkIcon(null), Icons.circle_outlined);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Wrap(
            children: [
              for (final key in ['Hiking', 'Pets', 'School'])
                FilterChip(
                  avatar: Icon(waymarkIcon(key)),
                  label: Text(key),
                  selected: false,
                  onSelected: (_) {},
                ),
            ],
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.hiking), findsOneWidget);
    expect(find.byIcon(Icons.pets_outlined), findsOneWidget);
    expect(find.byIcon(Icons.school_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('icon picker searches, selects, and shows empty results', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var selected = 'Heart';

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Column(
              children: [
                Text('Selected: $selected'),
                FilledButton(
                  onPressed: () async {
                    final value = await showWaymarkIconPicker(
                      context,
                      selected: selected,
                    );
                    if (value != null) setState(() => selected = value);
                  },
                  child: const Text('Choose icon'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Choose icon'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Heart' &&
            widget.properties.selected == true,
      ),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('icon-search-field')),
      'hIkInG',
    );
    await tester.pump();
    expect(find.text('Hiking'), findsOneWidget);
    expect(find.text('Heart'), findsNothing);
    await tester.tap(find.text('Hiking'));
    await tester.pumpAndSettle();
    expect(find.text('Selected: Hiking'), findsOneWidget);

    await tester.tap(find.text('Choose icon'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('icon-search-field')),
      'no-such-icon',
    );
    await tester.pump();
    expect(find.text('No icons match “no-such-icon”.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Selected: Hiking'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mood foregrounds adapt to maintain contrast', (tester) async {
    double contrast(Color first, Color second) {
      final lighter = max(first.computeLuminance(), second.computeLuminance());
      final darker = min(first.computeLuminance(), second.computeLuminance());
      return (lighter + 0.05) / (darker + 0.05);
    }

    for (final theme in [WaymarkTheme.light, WaymarkTheme.dark]) {
      final colors = theme.extension<WaymarkColors>()!.moods;
      for (var index = 0; index < colors.length; index++) {
        final foreground = waymarkForeground(colors[index]);
        expect(contrast(colors[index], foreground), greaterThanOrEqualTo(3));
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: theme,
            home: Scaffold(
              body: MoodPicker(value: index + 1, onChanged: (_) {}),
            ),
          ),
        );
        expect(
          tester.widget<Icon>(find.byIcon(moodIcon('facial', index + 1))).color,
          foreground,
        );
      }
    }
  });

  test('light theme derives its accent from the logo coral', () {
    final expected = ColorScheme.fromSeed(
      seedColor: WaymarkTheme.logoAccent,
      brightness: Brightness.light,
      surface: const Color(0xFFF7F5F0),
    );
    expect(WaymarkTheme.light.colorScheme.primary, expected.primary);
  });

  testWidgets('dynamic background follows mood across pages', (tester) async {
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    final appDependencies = (await tester.runAsync(dependencies))!;

    await tester.pumpWidget(
      WaymarkApp(
        dependencies: appDependencies,
        themeMode: ThemeMode.light,
        enablePinGate: false,
        loadOnStart: false,
      ),
    );
    final today = tester
        .element(find.byType(TodayScreen))
        .read<TodayViewModel>();
    final settings = tester
        .element(find.byType(TodayScreen))
        .read<SettingsViewModel>();
    await tester.runAsync(
      () => Future.wait([
        today.load(),
        settings.load(),
      ]).timeout(const Duration(seconds: 5)),
    );
    await tester.pump();

    AnimatedContainer background() =>
        tester.widget(find.byKey(const ValueKey('dynamic-mood-background')));
    List<Color> colors() =>
        ((background().decoration! as BoxDecoration).gradient!
                as LinearGradient)
            .colors;

    expect(background().duration, Duration.zero);
    expect(colors()[0], colors()[1]);

    await tester.runAsync(() => today.logMood(2));
    await tester.pump();
    final lowMoodTint = colors()[0];
    expect(lowMoodTint, isNot(colors()[1]));

    await tester.tap(find.byIcon(Icons.menu_book_outlined).last);
    await tester.pump();
    expect(find.text('Journal'), findsWidgets);
    expect(colors()[0], lowMoodTint);

    await tester.runAsync(() => today.logMood(5));
    await tester.pump();
    expect(colors()[0], isNot(lowMoodTint));

    await tester.runAsync(
      () => settings.set('today_mood_background_enabled', 'false'),
    );
    await tester.pump();
    expect(colors()[0], colors()[1]);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(appDependencies.database.close);
  });

  testWidgets('new entry FAB opens dated entry actions on long press', (
    tester,
  ) async {
    await pumpApp(tester);
    final today = todayKey();
    final fab = find.byTooltip('New entry');

    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .isExtended,
      isFalse,
    );
    expect(find.text('New waymark'), findsNothing);

    await tester.tap(fab);
    await tester.pumpAndSettle();
    expect(
      tester
          .element(find.byType(EntryEditorScreen))
          .read<EditorViewModel>()
          .initialDateKey,
      today,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.longPress(fab);
    await tester.pumpAndSettle();
    expect(find.text('Add a waymark'), findsOneWidget);
    expect(find.text('Today'), findsWidgets);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Quick mood log'), findsOneWidget);

    await tester.tap(find.text('Yesterday'));
    await tester.pumpAndSettle();
    expect(
      tester
          .element(find.byType(EntryEditorScreen))
          .read<EditorViewModel>()
          .initialDateKey,
      addDays(today, -1),
    );
  });

  testWidgets('long-press action logs a quick mood', (tester) async {
    final appDependencies = await pumpApp(tester);

    await tester.longPress(find.byTooltip('New entry'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byTooltip('Heavy'),
      ),
    );
    await tester.pump();

    final today = tester
        .element(find.byType(TodayScreen))
        .read<TodayViewModel>();
    MoodEntry? entry;
    for (var attempt = 0; attempt < 100; attempt++) {
      await tester.pump(const Duration(milliseconds: 10));
      entry = await tester.runAsync<MoodEntry?>(
        () => appDependencies.entries.getByDate(todayKey()),
      );
      if (entry?.moodScore == 1 && !today.loggingMood) break;
    }
    await tester.pump();
    expect(entry?.moodScore, 1);
    expect(today.loggingMood, isFalse);
  });

  testWidgets('editor always uses the guided entry flow', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpApp(tester);
    await tester.tap(find.byTooltip('New entry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(
      () => tester
          .element(find.byType(EntryEditorScreen))
          .read<EditorViewModel>()
          .load(),
    );
    await tester.pump();

    expect(find.text('Capture this moment'), findsWidgets);
    expect(find.byType(SliverAppBar), findsOneWidget);
    expect(find.text('Basics'), findsOneWidget);
    expect(find.text('Activities'), findsOneWidget);
    expect(find.text('Sliders'), findsOneWidget);
    expect(find.text('Reflect'), findsOneWidget);
    expect(find.text('What happened?'), findsOneWidget);
    expect(find.text('PHOTOS'), findsNothing);
    final gestureArea = find.byKey(const ValueKey('entry-flow-gesture-area'));
    final gestureStart = tester.getTopLeft(gestureArea) + const Offset(40, 180);

    await tester.flingFrom(gestureStart, const Offset(-500, 0), 1000);
    await tester.pump();
    expect(
      tester
          .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
          .selected,
      {1},
    );
    await tester.flingFrom(gestureStart, const Offset(500, 0), 1000);
    await tester.pump();
    expect(
      tester
          .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
          .selected,
      {0},
    );

    tester
        .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
        .onSelectionChanged!({1});
    await tester.pump();
    expect(find.text('What happened?'), findsNothing);
    expect(find.text('happy'), findsOneWidget);
    expect(find.text('PHOTOS'), findsNothing);
    await tester.tap(find.widgetWithText(FilterChip, 'happy'));
    await tester.pump();

    tester
        .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
        .onSelectionChanged!({2});
    await tester.pump();
    expect(find.byType(Slider), findsWidgets);
    expect(
      tester.widget<Slider>(find.byType(Slider).first).activeColor,
      const Color(0xFF6366F1),
    );
    await tester.drag(find.byType(Slider).first, const Offset(100, 0));
    await tester.pump();
    expect(
      tester
          .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
          .selected,
      {2},
    );
    tester.widget<Slider>(find.byType(Slider).first).onChanged!(4);
    await tester.pump();
    expect(find.textContaining('4'), findsWidgets);
    expect(find.text('PHOTOS'), findsNothing);

    tester
        .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
        .onSelectionChanged!({1});
    await tester.pump();
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'happy'))
          .selected,
      isTrue,
    );

    tester
        .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
        .onSelectionChanged!({3});
    await tester.pump();
    expect(find.text('PHOTOS'), findsOneWidget);
    await tester.flingFrom(gestureStart, const Offset(500, 0), 1000);
    await tester.pump();
    expect(
      tester
          .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
          .selected,
      {2},
    );
    expect(find.textContaining('4'), findsWidgets);
  });

  testWidgets('entry steps remain accessible at large text scales', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester);
    await tester.tap(find.byTooltip('New entry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(
      () => tester
          .element(find.byType(EntryEditorScreen))
          .read<EditorViewModel>()
          .load(),
    );
    await tester.pump();

    final navigation = find.byType(SegmentedButton<int>);
    expect(
      find.descendant(of: navigation, matching: find.byType(FittedBox)),
      findsNothing,
    );
    for (final label in ['Basics', 'Activities', 'Sliders', 'Reflect']) {
      expect(find.byTooltip(label), findsOneWidget);
      expect(
        find.descendant(of: navigation, matching: find.bySemanticsLabel(label)),
        findsOneWidget,
      );
    }
    await tester.tap(find.byTooltip('Sliders'));
    await tester.pump();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pump();
    expect(
      find.bySemanticsLabel(RegExp('Sleep Quality slider')),
      findsOneWidget,
    );
    tester.widget<SegmentedButton<int>>(navigation).onSelectionChanged!({1});
    await tester.pump();
    expect(tester.widget<SegmentedButton<int>>(navigation).selected, {1});
    final footer = find.byKey(const ValueKey('entry-flow-navigation'));
    expect(
      find.descendant(of: footer, matching: find.byTooltip('Back')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: footer, matching: find.byTooltip('Continue')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    tester.platformDispatcher.textScaleFactorTestValue = 3.2;
    await tester.pump();
    expect(find.byType(EntryEditorScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('entry flow keeps its primary action visible', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpApp(tester);
    await tester.tap(find.byTooltip('New entry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(
      () => tester
          .element(find.byType(EntryEditorScreen))
          .read<EditorViewModel>()
          .load(),
    );
    await tester.pump();

    final continueButton = find.widgetWithText(FilledButton, 'Continue');
    final footer = find.byKey(const ValueKey('entry-flow-navigation'));
    expect(continueButton, findsOneWidget);
    expect(footer, findsOneWidget);
    final footerTop = tester.getTopLeft(footer).dy;

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pump();
    expect(continueButton, findsOneWidget);
    expect(tester.getTopLeft(footer).dy, footerTop);

    await tester.tap(continueButton);
    await tester.pump();
    expect(continueButton, findsOneWidget);
    expect(
      tester
          .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
          .selected,
      {1},
    );

    tester
        .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
        .onSelectionChanged!({3});
    await tester.pump();
    expect(continueButton, findsNothing);
    expect(find.widgetWithText(FilledButton, 'Save waymark'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editor closes before background insights refresh finishes', (
    tester,
  ) async {
    final appDependencies = (await tester.runAsync(dependencies))!;
    addTearDown(appDependencies.database.close);
    final editor = EditorViewModel(
      appDependencies,
      initialDateKey: '2026-01-15',
    );
    final today = TodayViewModel(appDependencies);
    final journal = JournalViewModel(
      appDependencies,
      now: DateTime(2026, 1, 15),
    );
    final goals = GoalsViewModel(appDependencies);
    final insights = _BlockingInsightsViewModel(appDependencies);
    addTearDown(() {
      editor.dispose();
      today.dispose();
      journal.dispose();
      goals.dispose();
      insights.dispose();
    });
    await tester.runAsync(editor.load);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: today),
          ChangeNotifierProvider.value(value: journal),
          ChangeNotifierProvider.value(value: goals),
          ChangeNotifierProvider<InsightsViewModel>.value(value: insights),
        ],
        child: MaterialApp(
          theme: WaymarkTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () => unawaited(
                  Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => ChangeNotifierProvider.value(
                        value: editor,
                        child: const EntryEditorScreen(),
                      ),
                    ),
                  ),
                ),
                child: const Text('Open editor'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Save and close'));
    for (var attempt = 0; attempt < 500; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
      if (find.byType(EntryEditorScreen).evaluate().isEmpty) break;
    }

    expect(find.byType(EntryEditorScreen), findsNothing);
    expect(insights.refreshStarted, isTrue);
    expect(
      (await tester.runAsync(
        () => appDependencies.entries.getByDate('2026-01-15'),
      ))?.moodScore,
      3,
    );

    insights.finishRefresh();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  });

  test('theme preference maps, notifies, and persists', () async {
    final appDependencies = await dependencies();
    addTearDown(appDependencies.database.close);
    await appDependencies.settings.setPreference('theme', 'dark');
    final viewModel = SettingsViewModel(appDependencies);
    await viewModel.load();
    expect(viewModel.themeMode, ThemeMode.dark);

    var notifications = 0;
    viewModel.addListener(() => notifications++);
    await viewModel.set('theme', 'light');

    expect(viewModel.themeMode, ThemeMode.light);
    expect(notifications, 1);
    expect(await appDependencies.settings.preference('theme'), 'light');
    viewModel.dispose();
  });

  testWidgets('main settings toggles health and weather', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final appDependencies = (await tester.runAsync(dependencies))!;
    await tester.runAsync(() async {
      await appDependencies.settings.setPreference('health_enabled', 'true');
      await appDependencies.settings.setPreference('weather_enabled', 'true');
    });
    final settings = SettingsViewModel(appDependencies);
    await tester.runAsync(settings.load);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          theme: WaymarkTheme.light,
          home: const SettingsScreen(),
        ),
      ),
    );

    final health = find.byKey(const ValueKey('health-settings-toggle'));
    final weather = find.byKey(const ValueKey('weather-settings-toggle'));
    expect(health, findsOneWidget);
    expect(weather, findsOneWidget);
    expect(find.text('Enabled for new and edited entries.'), findsOneWidget);
    expect(
      find.text(
        'Enabled · approximate location is sent to Open-Meteo when logging or editing today.',
      ),
      findsOneWidget,
    );

    expect(tester.widget<SwitchListTile>(health).onChanged, isNotNull);
    await tester.runAsync(() => settings.toggleHealth(false));
    await tester.pump();
    expect(settings.pref('health_enabled'), 'false');
    expect(
      await tester.runAsync(
        () => appDependencies.settings.preference('health_enabled'),
      ),
      'false',
    );

    expect(tester.widget<SwitchListTile>(weather).onChanged, isNotNull);
    await tester.runAsync(() => settings.toggleWeather(false));
    await tester.pump();
    expect(settings.pref('weather_enabled'), 'false');
    expect(
      await tester.runAsync(
        () => appDependencies.settings.preference('weather_enabled'),
      ),
      'false',
    );
    expect(
      find.text('Off · permission is requested when enabled.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Off · enabling sends approximate location to Open-Meteo when logging or editing today.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    settings.dispose();
    await tester.runAsync(appDependencies.database.close);
  });

  testWidgets('reminder time uses the localized native picker', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final appDependencies = (await tester.runAsync(dependencies))!;
    await tester.runAsync(
      () => appDependencies.settings.setPreference('reminder_time', '20:00'),
    );
    final settings = SettingsViewModel(appDependencies);
    await tester.runAsync(settings.load);
    addTearDown(() async {
      settings.dispose();
      await tester.runAsync(appDependencies.database.close);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          theme: WaymarkTheme.light,
          home: const SettingsScreen(),
        ),
      ),
    );
    final expected = MaterialLocalizations.of(
      tester.element(find.byType(SettingsScreen)),
    ).formatTimeOfDay(const TimeOfDay(hour: 20, minute: 0));
    await tester.tap(find.text('Reminders'));
    await tester.pumpAndSettle();

    expect(find.text(expected), findsOneWidget);
    await tester.tap(find.text(expected));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('PIN setup is private, numeric, and self-validating', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final appDependencies = (await tester.runAsync(dependencies))!;
    final settings = SettingsViewModel(appDependencies);
    await tester.runAsync(settings.load);
    addTearDown(() async {
      settings.dispose();
      await tester.runAsync(appDependencies.database.close);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          theme: WaymarkTheme.light,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.tap(find.text('Privacy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set PIN'));
    await tester.pumpAndSettle();

    TextField field() => tester.widget(find.byType(TextField));
    expect(field().obscureText, isTrue);
    expect(field().keyboardType, TextInputType.number);
    expect(field().maxLength, 6);
    await tester.enterText(find.byType(TextFormField), '123');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Enter 4–6 digits.'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '1234');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm PIN'), findsOneWidget);
    expect(field().obscureText, isTrue);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('Bio settings persist personal details', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final appDependencies = (await tester.runAsync(dependencies))!;
    final settings = SettingsViewModel(appDependencies);
    await tester.runAsync(settings.load);

    Future<void> waitForPreference(String key, String value) async {
      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 20; attempt++) {
          if (settings.pref(key) == value) return;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
    }

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          theme: WaymarkTheme.light,
          home: const SettingsScreen(),
        ),
      ),
    );

    final bioLink = find.byKey(const ValueKey('bio-settings-link'));
    expect(bioLink, findsOneWidget);
    expect(
      tester.widget<ListTile>(find.byType(ListTile).first).key,
      const ValueKey('bio-settings-link'),
    );
    await tester.tap(bioLink);
    await tester.pumpAndSettle();
    expect(find.text('Bio'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('bio-name-tile')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Alex');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await waitForPreference('bio_name', 'Alex');
    expect(settings.pref('bio_name'), 'Alex');

    await tester.runAsync(
      () => settings.set('bio_date_of_birth', '1990-01-02'),
    );
    await tester.pump();
    final birthDate = find.byKey(const ValueKey('bio-date-of-birth-tile'));
    final formattedDate = MaterialLocalizations.of(
      tester.element(birthDate),
    ).formatMediumDate(DateTime(1990, 1, 2));
    expect(find.text(formattedDate), findsOneWidget);
    await tester.tap(birthDate);
    await tester.pumpAndSettle();
    final picker = tester.widget<DatePickerDialog>(
      find.byType(DatePickerDialog),
    );
    final now = DateTime.now();
    expect(picker.lastDate, DateTime(now.year, now.month, now.day));
    await tester.tap(find.text('3').last);
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'OK'));
    await tester.pumpAndSettle();
    await waitForPreference('bio_date_of_birth', '1990-01-03');
    expect(settings.pref('bio_date_of_birth'), '1990-01-03');
    await tester.tap(find.byTooltip('Clear date of birth'));
    await tester.pump();
    await waitForPreference('bio_date_of_birth', '');
    expect(settings.pref('bio_date_of_birth'), isEmpty);

    Future<void> chooseGender(String value) async {
      await tester.tap(find.byKey(const ValueKey('bio-gender-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(value).last);
      await tester.pumpAndSettle();
    }

    await chooseGender('Non-binary');
    await waitForPreference('bio_gender', 'Non-binary');
    expect(settings.pref('bio_gender'), 'Non-binary');
    await chooseGender('Self-describe');
    expect(find.text('Describe your gender'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButton<String>>(
            find.byKey(const ValueKey('bio-gender-dropdown')),
          )
          .value,
      'Non-binary',
    );

    await chooseGender('Self-describe');
    await tester.enterText(find.byType(TextFormField), 'Agender');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await waitForPreference('bio_gender', 'Agender');
    await tester.pump();
    expect(settings.pref('bio_gender'), 'Agender');
    expect(find.text('Agender'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    settings.dispose();
    await tester.runAsync(appDependencies.database.close);
  });

  testWidgets('secondary appearance settings use themed controls', (
    tester,
  ) async {
    final appDependencies = (await tester.runAsync(dependencies))!;
    final settings = SettingsViewModel(appDependencies);
    await tester.runAsync(settings.load);

    for (final theme in [WaymarkTheme.light, WaymarkTheme.dark]) {
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: settings,
          child: MaterialApp(theme: theme, home: const SettingsScreen()),
        ),
      );
      expect(find.text('Entry flow'), findsNothing);
      await tester.tap(find.text('Appearance').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final screen = find
          .ancestor(
            of: find.text('Appearance').last,
            matching: find.byType(WaymarkScreen),
          )
          .last;
      final surface = find.descendant(
        of: screen,
        matching: find.byType(Material),
      );
      expect(tester.widget<Material>(surface.first).color, Colors.transparent);

      final cards = find.descendant(
        of: screen,
        matching: find.byType(WaymarkCard),
      );
      expect(cards, findsNWidgets(4));
      for (var index = 1; index < cards.evaluate().length; index++) {
        expect(
          tester.getTopLeft(cards.at(index)).dy -
              tester.getBottomLeft(cards.at(index - 1)).dy,
          12,
        );
      }
      expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(2));
      expect(find.bySemanticsLabel(RegExp('Mood icons')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Theme')), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    }

    await tester.pumpWidget(const SizedBox());
    settings.dispose();
    await tester.runAsync(appDependencies.database.close);
  });

  testWidgets('activity group colors are expanded and persist', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final appDependencies = (await tester.runAsync(dependencies))!;
    final settings = SettingsViewModel(appDependencies);
    await tester.runAsync(settings.load);

    Future<void> openColorPicker(ThemeData theme) async {
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: settings,
          child: MaterialApp(
            key: UniqueKey(),
            theme: theme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Groups & activities'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Groups & activities'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Style Emotions'));
      await tester.pumpAndSettle();
    }

    await openColorPicker(WaymarkTheme.light);
    final swatches = find.byWidgetPredicate(
      (widget) =>
          widget is IconButton && (widget.tooltip?.startsWith('#') ?? false),
    );
    expect(swatches, findsAtLeastNWidgets(18));
    expect(find.byTooltip('#78716C'), findsOneWidget);
    expect(find.byTooltip('#14B8A6'), findsOneWidget);

    await tester.tap(find.byTooltip('#14B8A6'));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byTooltip('#14B8A6'),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => settings.styleGroup('grp-emotions', color: '#14B8A6'),
    );
    expect(
      settings.groups.firstWhere((group) => group.id == 'grp-emotions').color,
      '#14B8A6',
    );

    await openColorPicker(WaymarkTheme.dark);
    expect(
      find.descendant(
        of: find.byTooltip('#14B8A6'),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    settings.dispose();
    await tester.runAsync(appDependencies.database.close);
  });

  testWidgets('slider style selection persists and renders', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final appDependencies = (await tester.runAsync(dependencies))!;
    final settings = SettingsViewModel(appDependencies);
    await tester.runAsync(settings.load);
    await tester.runAsync(
      () => settings.addSlider(
        name: 'Energy',
        min: 1,
        max: 5,
        color: '#EC4899',
        icon: 'Hiking',
      ),
    );
    final slider = settings.groups.firstWhere(
      (group) => group.name == 'Energy',
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          theme: WaymarkTheme.light,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Groups & activities'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Groups & activities'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Energy'), 500);
    expect(find.text('Energy'), findsOneWidget);
    expect(find.byIcon(Icons.hiking), findsWidgets);

    await tester.tap(find.text('Energy'));
    await tester.pumpAndSettle();
    expect(find.text('Icon: Hiking'), findsOneWidget);
    expect(find.text('Color'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byTooltip('#EC4899'),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byTooltip('#14B8A6'));
    await tester.tap(find.byTooltip('#14B8A6'));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byTooltip('#14B8A6'),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    expect(
      settings.groups.firstWhere((group) => group.id == slider.id).color,
      '#14B8A6',
    );

    await tester.runAsync(
      () => settings.updateSlider(
        slider.id,
        name: slider.name,
        min: slider.sliderMin!,
        max: slider.sliderMax!,
        labels: slider.sliderLabels,
        icon: 'Pets',
      ),
    );
    expect(
      settings.groups.firstWhere((group) => group.id == slider.id).icon,
      'Pets',
    );

    await tester.pumpWidget(const SizedBox());
    settings.dispose();
    await tester.runAsync(appDependencies.database.close);
  });

  testWidgets('backup and Daylio imports expose shared busy state', (
    tester,
  ) async {
    final json = Completer<void>();
    final daylio = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DataImportActions(
            onExport: () async {},
            onArchiveImport: () async {},
            onJsonImport: () => json.future,
            onDaylioImport: () async {
              try {
                await daylio.future;
              } on Object {
                // The production callback reports the actionable error.
              }
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Import data-only JSON'));
    await tester.pump();
    expect(find.text('Importing data-only JSON…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('json-import-button')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('daylio-import-button')),
          )
          .onPressed,
      isNull,
    );
    json.complete();
    await tester.pumpAndSettle();
    expect(find.text('Importing data-only JSON…'), findsNothing);

    await tester.tap(find.text('Import Daylio CSV'));
    await tester.pump();
    expect(find.text('Importing Daylio CSV…'), findsOneWidget);
    daylio.completeError(const FormatException('Bad CSV'));
    await tester.pumpAndSettle();
    expect(find.text('Importing Daylio CSV…'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('json-import-button')),
          )
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('data settings uses file import and export actions', (
    tester,
  ) async {
    final appDependencies = (await tester.runAsync(dependencies))!;
    final settings = SettingsViewModel(appDependencies);
    await tester.runAsync(settings.load);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          theme: WaymarkTheme.light,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data'));
    await tester.pumpAndSettle();

    expect(find.text('Export full backup (ZIP)'), findsOneWidget);
    expect(find.text('Import full backup (ZIP)'), findsOneWidget);
    expect(find.text('Import data-only JSON'), findsOneWidget);
    expect(find.text('Import Daylio CSV'), findsOneWidget);
    expect(find.text('Export JSON backup'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    settings.dispose();
    await tester.runAsync(appDependencies.database.close);
  });

  testWidgets('editor and settings routes animate forward and reverse', (
    tester,
  ) async {
    await pumpApp(tester, themeMode: ThemeMode.light);

    await tester.tap(find.byTooltip('New entry'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Capture this moment'), findsWidgets);
    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('How are you feeling?'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.settings_outlined).last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Appearance'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Appearance').last);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsWidgets);
  });

  testWidgets('mood picker uses the selected global icon set', (tester) async {
    final appDependencies = await pumpApp(tester, themeMode: ThemeMode.light);
    await tester.runAsync(() async {
      await appDependencies.settings.setPreference('mood_icon_set', 'weather');
      await tester
          .element(find.byType(TodayScreen))
          .read<SettingsViewModel>()
          .load();
    });
    await tester.pump();

    final moodSemantics = tester.widget<Semantics>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Bright mood, 4 of 5',
      ),
    );
    expect(moodSemantics.properties.button, isTrue);
    expect(moodSemantics.properties.selected, isTrue);
    expect(find.byIcon(Icons.wb_cloudy_outlined), findsWidgets);
    expect(find.byIcon(Icons.sentiment_satisfied), findsNothing);
  });

  testWidgets('entry mood graph defaults on and can be disabled', (
    tester,
  ) async {
    final appDependencies = (await tester.runAsync(dependencies))!;
    final settings = SettingsViewModel(appDependencies);
    await tester.runAsync(settings.load);
    final logs = [
      MoodLog(
        id: 'morning',
        entryId: 'entry',
        moodScore: 2,
        loggedAt: DateTime(2026, 7, 12, 8),
      ),
      MoodLog(
        id: 'evening',
        entryId: 'entry',
        moodScore: 5,
        loggedAt: DateTime(2026, 7, 12, 20),
      ),
    ];
    Finder graph() => find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          (widget.properties.label ?? '').startsWith('Mood graph with'),
    );

    Future<void> pumpCard(List<MoodLog> moodLogs, ThemeData theme) =>
        tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: settings,
            child: MaterialApp(
              theme: theme,
              home: Scaffold(
                body: EntryPreview(
                  title: 'Graph test',
                  excerpt: '',
                  mood: 3,
                  date: 'Today',
                  moodLogs: moodLogs,
                ),
              ),
            ),
          ),
        );

    expect(settings.pref('entry_mood_graph_enabled'), 'true');
    await pumpCard(logs, WaymarkTheme.light);
    expect(graph(), findsOneWidget);
    expect(
      tester.widget<Semantics>(graph()).properties.label,
      contains('8:00 AM: mood 2 of 5; 8:00 PM: mood 5 of 5'),
    );

    await pumpCard([logs.first], WaymarkTheme.light);
    expect(graph(), findsNothing);
    await pumpCard(const [], WaymarkTheme.light);
    expect(graph(), findsNothing);

    await pumpCard(logs, WaymarkTheme.dark);
    expect(graph(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.runAsync(
      () => settings.set('entry_mood_graph_enabled', 'false'),
    );
    await tester.pump();
    expect(graph(), findsNothing);
    expect(
      await tester.runAsync(
        () => appDependencies.settings.preference('entry_mood_graph_enabled'),
      ),
      'false',
    );

    await tester.pumpWidget(const SizedBox());
    settings.dispose();
    await tester.runAsync(appDependencies.database.close);
  });

  testWidgets('dense entry card previews render in light and dark themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final preview in [entryCardLightPreview(), entryCardDarkPreview()]) {
      await tester.pumpWidget(preview);
      expect(find.byType(EntryPreview), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              (widget.properties.label ?? '').startsWith('Mood ') &&
              (widget.properties.label ?? '').contains(' at '),
        ),
        findsNWidgets(4),
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              (widget.properties.label ?? '').startsWith(
                'Mood graph with 4 entries',
              ),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('dark compact card wraps its mood timeline', (tester) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(entryCardDarkPreview());

    final moods = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          (widget.properties.label ?? '').startsWith('Mood ') &&
          (widget.properties.label ?? '').contains(' at '),
    );
    expect(moods, findsNWidgets(4));
    expect(
      tester.getTopLeft(moods.at(3)).dy,
      greaterThan(tester.getTopLeft(moods.at(0)).dy),
    );
    expect(find.text('Important'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('entry card fallback mood includes the entry time', (
    tester,
  ) async {
    final occurredAt = DateTime(2026, 7, 12, 18, 40);
    await tester.pumpWidget(
      MaterialApp(
        theme: WaymarkTheme.light,
        home: Scaffold(
          body: EntryPreview(
            title: 'A single check-in',
            excerpt: '',
            mood: 4,
            date: 'Today',
            occurredAt: occurredAt,
          ),
        ),
      ),
    );

    final time = TimeOfDay.fromDateTime(
      occurredAt,
    ).format(tester.element(find.byType(EntryPreview)));
    expect(find.text(time), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Mood 4 of 5 at $time',
      ),
      findsOneWidget,
    );
  });

  testWidgets('entry cards respect the global mood icon set', (tester) async {
    final appDependencies = (await tester.runAsync(dependencies))!;
    addTearDown(appDependencies.database.close);
    await tester.runAsync(() async {
      await appDependencies.settings.setPreference('mood_icon_set', 'abstract');
    });
    final settings = SettingsViewModel(appDependencies);
    await tester.runAsync(settings.load);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          theme: WaymarkTheme.light,
          home: Scaffold(
            body: EntryPreview(
              title: 'A single check-in',
              excerpt: '',
              mood: 5,
              date: 'Today',
              occurredAt: DateTime(2026, 7, 12, 18, 40),
            ),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.keyboard_double_arrow_up), findsOneWidget);
    expect(find.byIcon(Icons.sentiment_very_satisfied), findsNothing);
    settings.dispose();
  });

  testWidgets('entry card long press menu dispatches edit and delete', (
    tester,
  ) async {
    var edits = 0;
    var deletes = 0;

    Future<void> openMenu() async {
      await tester.longPress(find.byType(EntryPreview));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: WaymarkTheme.light.copyWith(
          splashFactory: NoSplash.splashFactory,
        ),
        home: Scaffold(
          body: EntryPreview(
            title: 'A single check-in',
            excerpt: '',
            mood: 5,
            date: 'Today',
            onEdit: () => edits++,
            onDelete: () => deletes++,
          ),
        ),
      ),
    );

    expect(find.byType(PopupMenuButton<String>), findsNothing);
    await openMenu();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(deletes, 1);

    await openMenu();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(edits, 1);
  });

  testWidgets('journal entry delete asks for confirmation', (tester) async {
    final appDependencies = (await tester.runAsync(dependencies))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(appDependencies.database.close);
    });
    await tester.runAsync(() async {
      await appDependencies.entries.save(
        EntryInput(
          dateKey: DateTime.now().toIso8601String().split('T').first,
          title: 'Journal entry',
          moodScore: 4,
        ),
      );
    });
    final journal = JournalViewModel(appDependencies);
    await tester.runAsync(journal.load);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider.value(value: appDependencies),
          ChangeNotifierProvider.value(value: journal),
        ],
        child: MaterialApp(
          theme: WaymarkTheme.light.copyWith(
            splashFactory: NoSplash.splashFactory,
          ),
          home: const JournalScreen(),
        ),
      ),
    );

    expect(find.byType(PopupMenuButton<String>), findsNothing);
    await tester.longPress(find.byType(EntryPreview).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Delete entry'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Journal entry'), findsOneWidget);
    journal.dispose();
  });

  testWidgets('entry card shows daily context and expandable journal', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final journal = List.filled(80, 'journal').join(' ');
    await tester.pumpWidget(
      MaterialApp(
        theme: WaymarkTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: EntryPreview(
              title: 'A full day',
              excerpt: journal,
              mood: 4,
              date: '2026-07-12',
              occurredAt: DateTime(2026, 7, 12, 18, 40),
              importantReason:
                  'Anniversary with a long reason that must remain visible',
              weatherTempC: 21.4,
              weatherCondition: 'Clear',
              health: const HealthSummary(
                steps: 8420,
                activeCalories: 356,
                distanceMeters: 6100,
                workouts: 1,
              ),
              moodLogs: [
                MoodLog(
                  id: 'morning',
                  entryId: 'entry',
                  moodScore: 2,
                  loggedAt: DateTime(2026, 7, 12, 8),
                ),
                MoodLog(
                  id: 'midday',
                  entryId: 'entry',
                  moodScore: 3,
                  loggedAt: DateTime(2026, 7, 12, 12),
                ),
                MoodLog(
                  id: 'afternoon',
                  entryId: 'entry',
                  moodScore: 4,
                  loggedAt: DateTime(2026, 7, 12, 16),
                ),
                MoodLog(
                  id: 'evening',
                  entryId: 'entry',
                  moodScore: 5,
                  loggedAt: DateTime(2026, 7, 12, 20),
                ),
              ],
              selectedOptions: [
                GroupOption(
                  id: 'walk',
                  groupId: 'activity',
                  name: 'Walk',
                  icon: 'Footprints',
                  groupColor: '#3B82F6',
                  sortOrder: 0,
                  createdAt: DateTime(2026),
                ),
              ],
              sliderValues: const [
                SliderValue(
                  id: 'sleep',
                  groupId: 'sleep',
                  groupName: 'Sleep quality across the whole night',
                  groupColor: '#3B82F6',
                  groupIcon: 'Moon',
                  value: 4,
                  notes: 'Rested',
                  sliderMin: 1,
                  sliderMax: 5,
                  sliderLabels: [
                    'Poor',
                    'Low',
                    'Okay',
                    'Exceptionally restorative',
                    'Great',
                  ],
                ),
              ],
              promptAnswers: const [
                PromptAnswer(
                  id: 'answer',
                  promptId: 'prompt',
                  question: 'What helped today?',
                  answer: 'A long walk',
                ),
              ],
              photos: [
                EntryPhoto(
                  id: 'photo',
                  entryId: 'entry',
                  relativePath: 'sunset.jpg',
                  sortOrder: 0,
                  createdAt: DateTime(2026),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('2026-07-12 ·'), findsOneWidget);
    final importance = find.text(
      'Anniversary with a long reason that must remain visible',
    );
    expect(importance, findsOneWidget);
    expect(tester.widget<Text>(importance).maxLines, isNull);
    expect(find.text('21°C · Clear'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_outlined), findsOneWidget);
    expect(find.text('Mood entries'), findsOneWidget);
    expect(
      tester.widget<LineChart>(find.byType(LineChart)).duration,
      Duration.zero,
    );
    expect(find.text('8420 steps'), findsOneWidget);
    expect(find.text('356 kcal'), findsOneWidget);
    expect(find.text('6.1 km'), findsOneWidget);
    expect(find.text('1 workout'), findsOneWidget);
    expect(
      find.descendant(
        of: find
            .ancestor(of: find.text('8420 steps'), matching: find.byType(Row))
            .first,
        matching: find.byIcon(Icons.directions_walk),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.local_fire_department_outlined), findsOneWidget);
    expect(find.byIcon(Icons.route_outlined), findsOneWidget);
    expect(find.byIcon(Icons.fitness_center), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('8420 steps')).dy,
      greaterThan(tester.getTopLeft(find.text('Mood entries')).dy),
    );
    for (final score in [2, 3, 4, 5]) {
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              (widget.properties.label ?? '').startsWith(
                'Mood $score of 5 at ',
              ),
        ),
        findsOneWidget,
      );
    }
    final cardSemantics = tester.widget<Semantics>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'A full day, mood 4 of 5, 2026-07-12',
      ),
    );
    expect(cardSemantics.properties.button, isFalse);
    final sliderName = find.text('Sleep quality across the whole night');
    final sliderValue = find.text('Exceptionally restorative');
    expect(sliderName, findsOneWidget);
    expect(sliderValue, findsOneWidget);
    expect(tester.widget<Text>(sliderName).maxLines, isNull);
    expect(tester.widget<Text>(sliderValue).maxLines, isNull);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label ==
                'Sleep quality across the whole night: Exceptionally restorative, 4 on a 1–5 scale, Notes: Rested',
      ),
      findsOneWidget,
    );
    final sliderProgress = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(sliderProgress.minHeight, 7);
    expect(sliderProgress.color, const Color(0xFF3B82F6));
    expect(find.text('Rested'), findsOneWidget);
    final activityChip = tester.widget<Chip>(
      find.ancestor(of: find.text('Walk'), matching: find.byType(Chip)),
    );
    expect(
      activityChip.backgroundColor,
      const Color(0xFF3B82F6).withValues(alpha: 0.11),
    );
    expect(find.text('What helped today?'), findsOneWidget);
    expect(find.text('A long walk'), findsOneWidget);
    expect(find.text('sunset.jpg'), findsOneWidget);
    expect(tester.widget<Text>(find.text(journal)).maxLines, 4);
    await tester.tap(find.text('Show more'));
    await tester.pump();
    expect(tester.widget<Text>(find.text(journal)).maxLines, isNull);
    expect(find.text('Show less'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Show less'), 500);
    await tester.tap(find.text('Show less'));
    await tester.pump();
    expect(tester.widget<Text>(find.text(journal)).maxLines, 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('resolved entry photo opens a zoomable dialog', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: WaymarkTheme.light,
        home: Scaffold(
          body: EntryPreview(
            title: 'Photo day',
            excerpt: '',
            mood: 4,
            date: 'Today',
            photoPathResolver: (_) async => '/missing/sunset.jpg',
            photos: [
              EntryPhoto(
                id: 'photo',
                entryId: 'entry',
                relativePath: 'sunset.jpg',
                sortOrder: 0,
                createdAt: DateTime(2026),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final thumbnail = tester.widget<Image>(
      find.descendant(
        of: find.byTooltip('View photo sunset.jpg'),
        matching: find.byType(Image),
      ),
    );
    final pixelRatio = tester.view.devicePixelRatio;
    final thumbnailProvider = thumbnail.image as ResizeImage;
    expect(thumbnailProvider.width, (72 * pixelRatio).round());
    expect(thumbnailProvider.height, (72 * pixelRatio).round());

    await tester.tap(find.byTooltip('View photo sunset.jpg'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    final fullResolution = tester
        .widgetList<Image>(find.byType(Image))
        .where((image) => image.image is! ResizeImage);
    expect(fullResolution, isNotEmpty);

    await tester.tap(find.byTooltip('Close photo'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('photo-heavy history scrolls with bounded thumbnails', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: WaymarkTheme.light,
        home: ListView.builder(
          itemCount: 80,
          itemBuilder: (context, index) => EntryPreview(
            title: 'Photo entry $index',
            excerpt: '',
            mood: index % 5 + 1,
            date: 'Day $index',
            photoPathResolver: (_) async => '/missing/photo-$index.jpg',
            photos: [
              EntryPhoto(
                id: 'photo-$index',
                entryId: 'entry-$index',
                relativePath: 'photo-$index.jpg',
                sortOrder: 0,
                createdAt: DateTime(2026),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ListView), const Offset(0, -1600), 2500);
    await tester.pumpAndSettle();

    final decodedImages = tester
        .widgetList<Image>(find.byType(Image))
        .map((image) => image.image)
        .whereType<ResizeImage>();
    expect(decodedImages, isNotEmpty);
    expect(
      decodedImages.every((image) => image.width == 144 && image.height == 144),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact phone layout has no overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpApp(tester, themeMode: ThemeMode.dark);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      Theme.of(
        tester.element(find.byType(Scaffold).first),
      ).extension<WaymarkColors>(),
      isNotNull,
    );
    await tester.tap(find.byTooltip('New entry'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => tester
          .element(find.byType(EntryEditorScreen))
          .read<EditorViewModel>()
          .load(),
    );
    await tester.pump();

    expect(find.byTooltip('Activities'), findsOneWidget);
    expect(find.byTooltip('Sliders'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
