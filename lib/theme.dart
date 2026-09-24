import 'package:flutter/material.dart';

/// Цвет-сид темы приложения (инженерный синий).
const kSeedColor = Color(0xFF1565C0);

/// Тема приложения (#131): единственный источник и для приложения, и для
/// тестов. В тестах тему брать отсюда (buildAppTheme), а не копировать —
/// иначе смена темы приложения не долетит до тестов, и они ложно зеленеют.
ThemeData buildAppTheme(Brightness brightness) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: kSeedColor,
        brightness: brightness,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        filled: true,
      ),
      cardTheme: const CardThemeData(
        elevation: 1,
        margin: EdgeInsets.zero,
      ),
    );

bool _isDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// Семантические статусные цвета, адаптивные к теме (#135).
///
/// Светлая тема — прежние литералы Material (поведение не меняется);
/// тёмная — приглушённые читаемые варианты. Контраст на тёмной
/// поверхности (#121212) — WCAG AA ≥ 4.5:1 (замерено формулой
/// относительной яркости WCAG):
///
/// | Роль             | Светлая         | Тёмная      | Контраст (тёмн.) |
/// |------------------|-----------------|-------------|------------------|
/// | успех            | Colors.green    | 0xFF81C784  | 9.3:1            |
/// | предупреждение   | Colors.amber    | 0xFFFFD54F  | 13.3:1           |
/// | ошибка           | Colors.red      | 0xFFEF9A9A  | 8.7:1            |
/// | второстепенный   | Colors.blueGrey | 0xFFB0BEC5  | 9.8:1            |
///
/// Светлые значения намеренно оставлены как были: их контраст на белом
/// (янтарный 1.6:1, зелёный 2.8:1) — отдельная задача, вне #135.
Color statusOkColor(BuildContext context) =>
    _isDark(context) ? const Color(0xFF81C784) : Colors.green;

Color statusWarnColor(BuildContext context) =>
    _isDark(context) ? const Color(0xFFFFD54F) : Colors.amber;

Color statusErrorColor(BuildContext context) =>
    _isDark(context) ? const Color(0xFFEF9A9A) : Colors.red;

Color statusSecondaryColor(BuildContext context) =>
    _isDark(context) ? const Color(0xFFB0BEC5) : Colors.blueGrey;
