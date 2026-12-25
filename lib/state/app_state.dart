import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n.dart';
import '../models/models.dart';
import '../theme.dart';

class AppState extends ChangeNotifier {
  static const _storage = FlutterSecureStorage();
  static const _panelsKey = 'panels_v1';
  static const _styleKey = 'style_v2';
  static const maxPanels = 20;

  late SharedPreferences _prefs;
  List<PanelConfig> _panels = [];
  Locale locale = const Locale('fa');
  ThemeMode themeMode = ThemeMode.dark;
  AppStyle style = AppStyle.glass;
  bool autoUpdateCheck = true;

  List<PanelConfig> get panels => List.unmodifiable(_panels);

  bool get canAddPanel => _panels.length < maxPanels;

  PanelConfig? panelById(String id) => _panels.where((p) => p.id == id).firstOrNull;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    locale = Locale(_prefs.getString('lang') ?? 'fa');
    currentLang = locale.languageCode;
    themeMode = ThemeMode.values.firstWhere(
        (m) => m.name == _prefs.getString('theme'),
        orElse: () => ThemeMode.dark);
    // A new key on purpose: everyone starts on the glass redesign once.
    style = AppStyle.values.firstWhere((v) => v.name == _prefs.getString(_styleKey),
        orElse: () => AppStyle.glass);
    autoUpdateCheck = _prefs.getBool('auto_update_check') ?? true;
    try {
      final raw = await _storage.read(key: _panelsKey);
      if (raw != null) {
        _panels = (jsonDecode(raw) as List)
            .map((e) => PanelConfig.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
    } catch (_) {
      _panels = [];
    }
  }

  Future<void> _save() => _storage.write(
      key: _panelsKey, value: jsonEncode(_panels.map((p) => p.toJson()).toList()));

  Future<void> upsert(PanelConfig p) async {
    final i = _panels.indexWhere((e) => e.id == p.id);
    if (i >= 0) {
      _panels[i] = p;
    } else {
      if (!canAddPanel) throw StateError('Maximum of $maxPanels panels reached');
      _panels.add(p);
    }
    notifyListeners();
    await _save();
  }

  Future<void> remove(String id) async {
    _panels.removeWhere((e) => e.id == id);
    notifyListeners();
    await _save();
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) newIndex--;
    final p = _panels.removeAt(oldIndex);
    _panels.insert(newIndex, p);
    notifyListeners();
    await _save();
  }

  void setLocale(String code) {
    locale = Locale(code);
    currentLang = code;
    _prefs.setString('lang', code);
    notifyListeners();
  }

  void setTheme(ThemeMode mode) {
    themeMode = mode;
    _prefs.setString('theme', mode.name);
    notifyListeners();
  }

  void setAutoUpdateCheck(bool v) {
    autoUpdateCheck = v;
    _prefs.setBool('auto_update_check', v);
    notifyListeners();
  }

  /// True at most once per [every]; remembers the time it said yes.
  bool updateCheckDue({Duration every = const Duration(hours: 12)}) {
    if (!autoUpdateCheck) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = _prefs.getInt('last_update_check') ?? 0;
    if (now - last < every.inMilliseconds) return false;
    _prefs.setInt('last_update_check', now);
    return true;
  }

  void setStyle(AppStyle v) {
    style = v;
    _prefs.setString(_styleKey, v.name);
    notifyListeners();
  }
}
