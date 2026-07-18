import 'package:flutter/material.dart';

Color waymarkForeground(Color background) {
  final luminance = background.computeLuminance();
  final whiteContrast = 1.05 / (luminance + 0.05);
  final blackContrast = (luminance + 0.05) / 0.05;
  return whiteContrast >= blackContrast ? Colors.white : Colors.black;
}

@immutable
class WaymarkColors extends ThemeExtension<WaymarkColors> {
  const WaymarkColors({
    required this.moods,
    required this.success,
    required this.warning,
  });

  final List<Color> moods;
  final Color success;
  final Color warning;

  @override
  WaymarkColors copyWith({
    List<Color>? moods,
    Color? success,
    Color? warning,
  }) => WaymarkColors(
    moods: moods ?? this.moods,
    success: success ?? this.success,
    warning: warning ?? this.warning,
  );

  @override
  WaymarkColors lerp(covariant WaymarkColors? other, double t) {
    if (other == null) return this;
    return WaymarkColors(
      moods: [
        for (var i = 0; i < moods.length; i++)
          Color.lerp(moods[i], other.moods[i], t)!,
      ],
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
    );
  }
}

class WaymarkTheme {
  static const logoAccent = Color(0xFFFE6C58);

  static const _lightMoods = [
    Color(0xFF536AA6),
    Color(0xFF4C8293),
    Color(0xFFD2943A),
    Color(0xFF62A36B),
    Color(0xFFE86D89),
  ];
  static const _darkMoods = [
    Color(0xFF8297D1),
    Color(0xFF74B0BE),
    Color(0xFFF0B65B),
    Color(0xFF8BC994),
    Color(0xFFFF91A8),
  ];

  static ThemeData get light => _build(
    Brightness.light,
    logoAccent,
    const Color(0xFFF7F5F0),
    _lightMoods,
  );
  static ThemeData get dark => _build(
    Brightness.dark,
    const Color(0xFF7AD1CC),
    const Color(0xFF101719),
    _darkMoods,
  );

  static ThemeData _build(
    Brightness brightness,
    Color seed,
    Color background,
    List<Color> moods,
  ) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      surface: background,
    );
    final text = Typography.material2021(
      platform: TargetPlatform.android,
    ).black.apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      textTheme: text.copyWith(
        displaySmall: text.displaySmall?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -1.2,
        ),
        headlineMedium: text.headlineMedium?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
      ),
      extensions: [
        WaymarkColors(
          moods: moods,
          success: const Color(0xFF4D9360),
          warning: const Color(0xFFD18B34),
        ),
      ],
      cardTheme: CardThemeData(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        elevation: 0,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        side: BorderSide.none,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      ),
    );
  }
}

extension WaymarkThemeContext on BuildContext {
  WaymarkColors get waymarkColors => Theme.of(this).extension<WaymarkColors>()!;
}
