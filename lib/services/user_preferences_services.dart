import 'package:shared_preferences/shared_preferences.dart';

class UserPreferencesServices {
  static const String _usernameKey = 'username';

  Future<String?> getUserName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_usernameKey);
  }

  Future<String?> saveUserName(String rawName) async {
    final name = rawName.trim();
    if (name.isEmpty) {
      return null;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_usernameKey, name);
    return name;
  }
}
