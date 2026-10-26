import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';

class UserSettings {
  const UserSettings({this.sound = true, this.tracking = true});
  final bool sound;
  final bool tracking;
}

class UserPreferencesServices {
  static const String _usernameKey = 'username';
  // SharedPreferences uses one process-wide cache, so writes and rollbacks must
  // be serialized across service instances, not only inside one dialog.
  static Future<void>? _writes;
  static final ValueNotifier<int> _changes = ValueNotifier(0);
  Listenable get changes => _changes;
  bool _closing = false;

  Future<String?> getUserName() => _enqueue(() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_usernameKey);
  });

  Future<String?> saveUserName(String rawName) async {
    final name = rawName.trim();
    if (name.isEmpty) return null;
    await _write(_usernameKey, name, 'Numele nu a putut fi salvat.');
    return name;
  }

  Future<UserSettings> loadSettings() => _enqueue(() async {
    final prefs = await SharedPreferences.getInstance();
    return UserSettings(
      sound: prefs.getBool('sound') ?? true,
      tracking: prefs.getBool('tracking') ?? true,
    );
  });

  Future<void> saveSound(bool value) =>
      _write('sound', value, 'Setarea nu a putut fi salvată.');
  Future<void> saveTracking(bool value) =>
      _write('tracking', value, 'Setarea nu a putut fi salvată.');

  Future<void> prepareToClose() {
    _closing = true;
    return _writes ?? Future.value();
  }

  void cancelClose() => _closing = false;

  Future<void> _write(String key, Object value, String message) {
    if (_closing) return Future.error(StateError('Aplicația se închide.'));
    return _enqueue(() async {
      final prefs = await SharedPreferences.getInstance();
      final previous = prefs.get(key);
      try {
        if (!await _set(prefs, key, value)) throw StateError(message);
        _changes.value++;
      } catch (_) {
        // Legacy SharedPreferences changes its cache before the platform write.
        // A rollback also restores that cache when persistence keeps failing.
        try {
          if (previous == null) {
            await prefs.remove(key);
          } else {
            await _set(prefs, key, previous);
          }
        } catch (_) {
          // The cache is updated synchronously, even when rollback I/O fails.
        }
        rethrow;
      }
    });
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final operation = (_writes ?? Future<void>.value()).then((_) => action());
    final tail = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _writes = tail;
    return operation.whenComplete(() {
      if (identical(_writes, tail)) _writes = null;
    });
  }

  Future<bool> _set(SharedPreferences prefs, String key, Object value) {
    if (value is bool) return prefs.setBool(key, value);
    return prefs.setString(key, value as String);
  }
}
