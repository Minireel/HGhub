import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

class BackupService {
  BackupService(String directory) : root = Directory(directory);

  static const format = 'hghub-backup';
  static const version = 1;
  static const _coreFiles = [
    'index.json',
    'groups.json',
    'library.json',
    'resolver-preferences.json',
    'updates.json',
  ];
  static const _appFiles = ['preferences.json', 'sources.json'];
  static const _optionalFiles = {'app/tauri-local-preferences.json'};
  static final _pluginId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

  final Directory root;

  Directory get _hpp => Directory('${root.path}${Platform.pathSeparator}hpp');

  Future<void> exportTo(File destination) async {
    final entries = <ArchiveFile>[];
    final files = <String>[];

    Future<void> addFile(String archivePath, File source) async {
      if (!await source.exists()) return;
      final bytes = await source.readAsBytes();
      entries.add(ArchiveFile.bytes(archivePath, bytes));
      files.add(archivePath);
    }

    for (final name in _coreFiles) {
      await addFile(
        'hpp/$name',
        File('${_hpp.path}${Platform.pathSeparator}$name'),
      );
    }
    final plugins = <String, File>{};
    if (await _hpp.exists()) {
      await for (final entity in _hpp.list()) {
        if (entity is! Directory) {
          continue;
        }
        final id = entity.path.split(Platform.pathSeparator).last;
        final source = File('${entity.path}${Platform.pathSeparator}plugin.js');
        if (_pluginId.hasMatch(id) && await source.exists()) {
          plugins[id] = source;
        }
      }
    }
    for (final id in plugins.keys.toList()..sort()) {
      await addFile('hpp/plugins/$id/plugin.js', plugins[id]!);
    }
    for (final name in _appFiles) {
      await addFile(
        'app/$name',
        File('${root.path}${Platform.pathSeparator}$name'),
      );
    }

    final manifest = <String, Object?>{
      'format': format,
      'version': version,
      'sourcePlatform': 'flutter',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'files': files,
    };
    entries.insert(
      0,
      ArchiveFile.string(
        'manifest.json',
        const JsonEncoder.withIndent('  ').convert(manifest),
      ),
    );

    destination.parent.createSync(recursive: true);
    final temporary = File('${destination.path}.tmp-${_stamp()}');
    final archive = Archive();
    for (final entry in entries) {
      archive.addFile(entry);
    }
    await temporary.writeAsBytes(ZipEncoder().encode(archive));
    await _replaceFile(temporary, destination);
  }

  Future<void> importFrom(File source) async {
    final archive = ZipDecoder().decodeBytes(
      await source.readAsBytes(),
      verify: true,
    );
    final entries = <String, ArchiveFile>{};
    for (final entry in archive) {
      if (!entry.isFile || entry.isSymbolicLink) {
        throw const FormatException('备份包含不支持的目录或符号链接');
      }
      if (!_safePath(entry.name) || entries.containsKey(entry.name)) {
        throw FormatException('备份路径无效或重复：${entry.name}');
      }
      entries[entry.name] = entry;
    }
    final manifestEntry = entries['manifest.json'];
    if (manifestEntry == null) throw const FormatException('缺少 manifest.json');
    final manifest = _jsonObject(manifestEntry, 'manifest.json');
    if (manifest['format'] != format || manifest['version'] != version) {
      throw const FormatException('不支持的备份格式或版本');
    }
    final platform = manifest['sourcePlatform'];
    if (platform != 'flutter' && platform != 'tauri') {
      throw const FormatException('备份来源平台无效');
    }
    final listed = manifest['files'];
    if (listed is! List || listed.any((value) => value is! String)) {
      throw const FormatException('manifest.files 必须是字符串数组');
    }
    final paths = listed.cast<String>();
    if (paths.toSet().length != paths.length ||
        paths.contains('manifest.json')) {
      throw const FormatException('manifest.files 包含重复或非法条目');
    }
    for (final path in paths) {
      if (!_isAllowed(path) || !entries.containsKey(path)) {
        throw FormatException('备份缺少或不允许的文件：$path');
      }
    }
    for (final path in entries.keys) {
      if (path != 'manifest.json' && !_isAllowed(path)) {
        throw FormatException('备份包含未知文件：$path');
      }
      if (path != 'manifest.json' &&
          !_optionalFiles.contains(path) &&
          !paths.contains(path)) {
        throw FormatException('文件未列入 manifest.files：$path');
      }
    }

    final writes = <(File, List<int>)>[];
    for (final path in paths) {
      if (path == 'app/tauri-local-preferences.json') {
        continue;
      }
      final entry = entries[path]!;
      var bytes = entry.content;
      if (path.endsWith('.json')) {
        _validateJson(bytes, path);
      }
      if (platform == 'tauri' && path == 'app/preferences.json') {
        bytes = _normalizeTauriPreferences(bytes);
      } else if (platform == 'tauri' && path == 'app/sources.json') {
        bytes = _normalizeTauriSources(bytes);
      }
      writes.add((_target(path), bytes));
    }
    for (final (target, bytes) in writes) {
      await _writeAtomically(target, bytes);
    }
  }

  File _target(String archivePath) {
    if (archivePath.startsWith('app/')) {
      return File(
        '${root.path}${Platform.pathSeparator}${archivePath.substring(4).replaceAll('/', Platform.pathSeparator)}',
      );
    }
    if (archivePath.startsWith('hpp/plugins/')) {
      final id = archivePath.substring(
        'hpp/plugins/'.length,
        archivePath.length - '/plugin.js'.length,
      );
      return File(
        '${_hpp.path}${Platform.pathSeparator}$id${Platform.pathSeparator}plugin.js',
      );
    }
    return File(
      '${_hpp.path}${Platform.pathSeparator}${archivePath.substring(4).replaceAll('/', Platform.pathSeparator)}',
    );
  }

  bool _isAllowed(String path) {
    if (path == 'app/preferences.json' ||
        path == 'app/sources.json' ||
        _optionalFiles.contains(path)) {
      return true;
    }
    if (path.startsWith('hpp/')) {
      final relative = path.substring(4);
      if (_coreFiles.contains(relative)) return true;
      final match = RegExp(r'^plugins/([^/]+)/plugin\.js$')
          .firstMatch(relative);
      return match != null && _pluginId.hasMatch(match.group(1)!);
    }
    return false;
  }

  bool _safePath(String path) {
    if (path.isEmpty ||
        path.startsWith('/') ||
        path.contains('\\') ||
        path.contains('\u0000')) {
      return false;
    }
    final parts = path.split('/');
    return parts.every(
      (part) => part.isNotEmpty && part != '.' && part != '..',
    );
  }

  Map<String, dynamic> _jsonObject(ArchiveFile entry, String path) {
    try {
      final value = jsonDecode(utf8.decode(entry.content));
      if (value is! Map<String, dynamic>) throw const FormatException();
      return value;
    } catch (_) {
      throw FormatException('$path 不是有效的 JSON 对象');
    }
  }

  void _validateJson(List<int> bytes, String path) {
    try {
      jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw FormatException('$path 不是有效的 JSON');
    }
  }

  Uint8List _normalizeTauriPreferences(List<int> bytes) {
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map<String, dynamic>) return Uint8List.fromList(bytes);
    final normalized = Map<String, dynamic>.from(value);
    // Tauri's "all sources" state is exported as an empty searchIds array.
    // Flutter uses an absent key for the same state.
    if (normalized['searchIds'] is List &&
        (normalized['searchIds'] as List).isEmpty) {
      normalized.remove('searchIds');
    }
    return Uint8List.fromList(utf8.encode(jsonEncode(normalized)));
  }

  Uint8List _normalizeTauriSources(List<int> bytes) {
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map<String, dynamic>) return Uint8List.fromList(bytes);
    final normalized = Map<String, dynamic>.from(value);
    // Tauri may omit order when no source order has been persisted yet.
    normalized.putIfAbsent('order', () => <String>[]);
    return Uint8List.fromList(utf8.encode(jsonEncode(normalized)));
  }

  Future<void> _writeAtomically(File target, List<int> bytes) async {
    await target.parent.create(recursive: true);
    final temporary = File('${target.path}.tmp-${_stamp()}');
    await temporary.writeAsBytes(bytes, flush: true);
    await _replaceFile(temporary, target);
  }

  Future<void> _replaceFile(File temporary, File target) async {
    if (await target.exists()) await target.delete();
    await temporary.rename(target.path);
  }

  String _stamp() =>
      '${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}';
}
