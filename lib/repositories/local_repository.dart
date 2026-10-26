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
  Future<AppData> load() async {
    await directory.create(recursive: true);
    if (!await file.exists() && !await backup.exists()) return AppData();
    try {
      return AppData.fromJson(jsonDecode(await file.readAsString()));
    } catch (_) {
      try {
        final d = AppData.fromJson(jsonDecode(await backup.readAsString()));
        warning = 'Date recuperate din backup.';
        final recovered = File('${file.path}.recovered');
        await recovered.writeAsString(jsonEncode(d.toJson()), flush: true);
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
        await file.copy(backup.path);
      }
      await temp.rename(file.path);
    });
    _tail = result.catchError((Object _) {});
    return result;
  }
}
