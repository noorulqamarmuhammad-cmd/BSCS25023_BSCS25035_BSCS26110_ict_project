import 'package:flutter/material.dart';

const kGreen = Color(0xFF0B5D3B);
const kNavy = Color(0xFF14284B);
const kBg = Color(0xFFF6F8F7);

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: kGreen, primary: kGreen, secondary: kNavy);
  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: kBg,
    appBarTheme: const AppBarTheme(backgroundColor: kGreen, foregroundColor: Colors.white, centerTitle: true),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
          backgroundColor: kGreen, foregroundColor: Colors.white,
          minimumSize: const Size(48, 48), shape: rounded),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48), shape: rounded, foregroundColor: kNavy),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white, indicatorColor: kGreen.withOpacity(0.15)),
  );
}
