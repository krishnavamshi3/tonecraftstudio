import 'package:flutter/material.dart';

/// Central theme. Design tokens live here so features never hard-code colors.
class AppTheme {
  static const _seed = Color(0xFF2563EB); // ToneCraft brand blue (from legacy UI)

  static ThemeData light() => _base(Brightness.light);
  static ThemeData dark() => _base(Brightness.dark);

  static ThemeData _base(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        elevation: 0,
        centerTitle: false,
      ),
    );
  }
}
