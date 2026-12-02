import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Dart implementation of the Android DownloadManager contract used by the UI.
/// It is intentionally file-backed so downloads survive app restarts on desktop.
class DesktopDownloadStore {
  DesktopDownloadStore({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  Directory? _directory;
  Future<void>? _ready;
  final Map<int, Map<String, dynamic>> _entries = {};
  int _nextId = 1;

  Future<void> _ensureReady() {
    return _ready ??= _load();
  }

  Future<void> _load() async {
    final root = await getApplicationSupportDirectory();
    _directory = Directory('${root.path}${Platform.pathSeparator}downloads');
    await _directory!.create(recursive: true);
    final file = File('${_directory!.path}${Platform.pathSeparator}downloads.json');
    if (!await file.exists()) return;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return;
      for (final raw in decoded.whereType<Map>()) {
        final row = Map<String, dynamic>.from(raw);
        final id = (row['id'] as num?)?.toInt();
        if (id == null || id <= 0) continue;
        _entries[id] = row;
        if (id >= _nextId) _nextId = id + 1;
      }
    } catch (_) {
      // A corrupt index should not prevent the app from starting.
    }
  }

  Future<void> _save() async {
    await _ensureReady();
    final file = File('${_directory!.path}${Platform.pathSeparator}downloads.json');
    await file.writeAsString(jsonEncode(_entries.values.toList()));
  }

  Future<int> enqueue({
    required String url,
    required Map<String, String> headers,
    required String fileName,
    required String title,
  }) async {
    await _ensureReady();
    final id = _nextId++;
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final path = '${_directory!.path}${Platform.pathSeparator}$id-$safeName';
    _entries[id] = {
      'id': id,
      'title': title,
      'status': 'pending',
      'bytes_downloaded': 0,
      'total_bytes': 0,
      'message': null,
      'local_uri': Uri.file(path).toString(),
      'path': path,
    };
    await _save();
    unawaited(_download(id, Uri.parse(url), headers, path));
    return id;
  }

  Future<void> _download(
    int id,
    Uri url,
    Map<String, String> headers,
    String path,
  ) async {
    final entry = _entries[id];
    if (entry == null) return;
    try {
      entry['status'] = 'downloading';
      await _save();
      final request = http.Request('GET', url)..headers.addAll(headers);
      final response = await _client.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('Download failed with HTTP ${response.statusCode}.');
      }
      entry['total_bytes'] = response.contentLength ?? 0;
      final output = File(path).openWrite();
      var downloaded = 0;
      var lastSave = DateTime.now();
      await for (final chunk in response.stream) {
        output.add(chunk);
        downloaded += chunk.length;
        entry['bytes_downloaded'] = downloaded;
        if (DateTime.now().difference(lastSave) >= const Duration(seconds: 1)) {
          lastSave = DateTime.now();
          await _save();
        }
      }
      await output.close();
      entry['status'] = 'complete';
      entry['message'] = null;
      await _save();
    } catch (error) {
      entry['status'] = 'failed';
      entry['message'] = error.toString();
      await _save();
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }

  Future<List<Map<String, dynamic>>> list() async {
    await _ensureReady();
    final rows = _entries.values
        .map((row) => Map<String, dynamic>.from(row)..remove('path'))
        .toList()
      ..sort((a, b) => (b['id'] as int).compareTo(a['id'] as int));
    return rows;
  }

  Future<void> dismiss(int id) async {
    await _ensureReady();
    _entries.remove(id);
    await _save();
  }

  Future<void> delete(int id) async {
    await _ensureReady();
    final entry = _entries.remove(id);
    final path = entry?['path'] as String?;
    if (path != null) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
    await _save();
  }
}
