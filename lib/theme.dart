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
