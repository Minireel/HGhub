import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hghub/backup.dart';

void main() {
  late Directory source;
  late Directory target;

  setUp(() {
    source = Directory.systemTemp.createTempSync('hghub-backup-source-');
    target = Directory.systemTemp.createTempSync('hghub-backup-target-');
  });

  tearDown(() {
    source.deleteSync(recursive: true);
    target.deleteSync(recursive: true);
  });

  Future<void> write(String path, String content, {Directory? root}) async {
    final file = File('${(root ?? source).path}${Platform.pathSeparator}$path');
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }

  test(
    'exports the portable allowlist and imports it without excluded data',
    () async {
      await write('preferences.json', '{"theme":"dark"}');
      await write('sources.json', '{"order":["demo"]}');
      await write('hpp/index.json', '[]');
      await write('hpp/groups.json', '{"groups":[]}');
      await write('hpp/library.json', '{"entries":{}}');
      await write('hpp/resolver-preferences.json', '{}');
      await write('hpp/updates.json', '{}');
      await write('hpp/demo.source/plugin.js', 'export default {};');
      await write('hpp/demo.source/storage.json', '{"token":"secret"}');
      await write('hpp/demo.source/cookies.json', '{"cookie":"secret"}');

      final archiveFile = File(
        '${source.parent.path}${Platform.pathSeparator}hghub-test.zip',
      );
      await BackupService(source.path).exportTo(archiveFile);

      final archive = ZipDecoder().decodeBytes(await archiveFile.readAsBytes());
      final names = archive.map((entry) => entry.name).toSet();
      expect(names, contains('manifest.json'));
      expect(names, contains('app/preferences.json'));
      expect(names, contains('hpp/plugins/demo.source/plugin.js'));
      expect(names, isNot(contains('hpp/demo.source/storage.json')));
      expect(names, isNot(contains('hpp/demo.source/cookies.json')));

      await write('hpp/demo.source/storage.json', 'keep', root: target);
      await write('hpp/demo.source/cookies.json', 'keep', root: target);
      await BackupService(target.path).importFrom(archiveFile);

      expect(
        File('${target.path}/preferences.json').readAsStringSync(),
        contains('dark'),
      );
      expect(
        File('${target.path}/hpp/demo.source/plugin.js').readAsStringSync(),
        contains('export default'),
      );
      expect(
        File('${target.path}/hpp/demo.source/storage.json').readAsStringSync(),
        'keep',
      );
      expect(
        File('${target.path}/hpp/demo.source/cookies.json').readAsStringSync(),
        'keep',
      );
    },
  );

  test('rejects traversal and unknown archive entries', () async {
    final archive = Archive();
    final manifest = jsonEncode({
      'format': 'hghub-backup',
      'version': 1,
      'sourcePlatform': 'flutter',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'files': ['../outside.json'],
    });
    archive.addFile(ArchiveFile.string('manifest.json', manifest));
    final file = File('${source.path}/bad.zip');
    await file.writeAsBytes(ZipEncoder().encode(archive));

    expect(
      () => BackupService(target.path).importFrom(file),
      throwsA(isA<FormatException>()),
    );
  });

  test('normalizes Tauri preferences and sources on import', () async {
    final archive = Archive();
    final manifest = jsonEncode({
      'format': 'hghub-backup',
      'version': 1,
      'sourcePlatform': 'tauri',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'files': [
        'app/preferences.json',
        'app/sources.json',
        'app/tauri-local-preferences.json',
      ],
    });
    archive.addFile(ArchiveFile.string('manifest.json', manifest));
    archive.addFile(
      ArchiveFile.string(
        'app/preferences.json',
        jsonEncode({'theme': 'dark', 'searchIds': <String>[]}),
      ),
    );
    archive.addFile(
      ArchiveFile.string('app/sources.json', jsonEncode(<String, dynamic>{})),
    );
    archive.addFile(
      ArchiveFile.string(
        'app/tauri-local-preferences.json',
        jsonEncode({'hpp.sourceTags': 'private'}),
      ),
    );
    final file = File('${source.path}/tauri.zip');
    await file.writeAsBytes(ZipEncoder().encode(archive));

    await BackupService(target.path).importFrom(file);

    final preferences = jsonDecode(
      File('${target.path}/preferences.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(preferences['theme'], 'dark');
    expect(preferences.containsKey('searchIds'), isFalse);
    expect(jsonDecode(File('${target.path}/sources.json').readAsStringSync()), {
      'order': <String>[],
    });
    expect(
      File('${target.path}/tauri-local-preferences.json').existsSync(),
      isFalse,
    );
  });
}
