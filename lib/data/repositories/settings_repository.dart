import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/rider_settings.dart';

class SettingsRepository {
  static const String _key = 'rider_flow_settings_v1';

  Future<RiderSettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) {
        return const RiderSettings();
      }
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return RiderSettings.fromJson(map);
    } catch (_) {
      return const RiderSettings();
    }
  }

  Future<void> save(RiderSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(settings.toJson()));
    } catch (_) {}
  }
}
