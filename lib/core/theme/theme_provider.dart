import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeProvider extends ChangeNotifier {
  ThemeProvider() {
    _load();
  }
  ThemeMode mode = ThemeMode.light;

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    mode = p.getBool('dark') == true ? ThemeMode.dark : ThemeMode.light;
    notifyListeners();
  }

  Future<void> toggle() async {
    mode = mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool('dark', mode == ThemeMode.dark);
  }
}
