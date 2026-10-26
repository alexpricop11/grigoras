import 'dart:convert';
import 'dart:io';

import '../models/app_data.dart';

class LocalRepository {
  LocalRepository(this.directory);
  final Directory directory;
  Future<void> _tail = Future.value();
  String? warning;
  File get file => File('${directory.path}/grigoras.json');
  File get backup => File('${directory.path}/grigoras.backup.json');
  File get corrupt => File('${directory.path}/grigoras.corrupt.json');

  AppData _decode(String payload) {
    final data = AppData.fromJson(jsonDecode(payload));
    final ids = <String>{};
    for (final task in data.tasks) {
      if (task.id.isEmpty ||
          !ids.add(task.id) ||
          task.title.trim().isEmpty ||
          task.priority < 0 ||
          task.priority > 2) {
        throw const FormatException('Date de task invalide.');
      }
    }
    final noteIds = <String>{};
    for (final note in data.notes) {
      if (note.id.isEmpty ||
          !noteIds.add(note.id) ||
          note.title.trim().isEmpty) {
        throw const FormatException('Date de notiță invalide.');
      }
    }
    return data;
  }

  Future<AppData> load() async {
    warning = null;
    await directory.create(recursive: true);
    if (!await file.exists() && !await backup.exists()) return AppData();
    try {
      return _decode(await file.readAsString());
    } catch (_) {
      try {
        final d = _decode(await backup.readAsString());
        warning = 'Date recuperate din backup.';
        final recovered = File('${file.path}.recovered');
        await recovered.writeAsString(jsonEncode(d.toJson()), flush: true);
        if (await file.exists()) await file.copy(corrupt.path);
        await recovered.rename(file.path);
        return d;
      } catch (_) {
        throw const FormatException(
          'Datele și backupul nu pot fi citite. Fișierele au fost păstrate.',
        );
      }
    }
  }

  Future<void> save(AppData data) {
    final payload = jsonEncode(data.toJson());
    final result = _tail.then((_) async {
      await directory.create(recursive: true);
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(payload, flush: true);
      if (await file.exists()) {
        // Keep the old generation until the new file is fully written.
        final previous = File('${backup.path}.tmp');
        await file.copy(previous.path);
        await previous.rename(backup.path);
      }
      await temp.rename(file.path);
    });
    _tail = result.catchError((Object _) {});
    return result;
  }
}
