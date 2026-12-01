import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App-level preferences: theme mode (bound to a notifier so the whole
/// app re-themes instantly) and printer choices. Printer keys match the
/// ones print.dart uses ('printer_mac'), so both stay in sync.
class AppPrefs {
  static const _kTheme = 'theme_mode'; // 0 system, 1 light, 2 dark
  static const kPrinterMac = 'printer_mac';
  static const kPrinterName = 'printer_name';
  static const kPaperMm = 'paper_mm'; // 80 or 58

  static final themeNotifier = ValueNotifier<ThemeMode>(ThemeMode.system);

  static Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    themeNotifier.value = switch (p.getInt(_kTheme) ?? 0) {
      1 => ThemeMode.light,
      2 => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  static Future<void> setThemeMode(ThemeMode mode) async {
    themeNotifier.value = mode;
    final p = await SharedPreferences.getInstance();
    await p.setInt(_kTheme, switch (mode) {
      ThemeMode.light => 1,
      ThemeMode.dark => 2,
      ThemeMode.system => 0,
    });
  }

  static Future<int> paperMm() async {
    final p = await SharedPreferences.getInstance();
    return p.getInt(kPaperMm) ?? 80;
  }

  static Future<void> setPaperMm(int mm) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(kPaperMm, mm);
  }

  static Future<void> setPrinter(String mac, String name) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(kPrinterMac, mac);
    await p.setString(kPrinterName, name);
  }

  static Future<(String, String)> printer() async {
    final p = await SharedPreferences.getInstance();
    return (
      p.getString(kPrinterMac) ?? '',
      p.getString(kPrinterName) ?? ''
    );
  }
}
