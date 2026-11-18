import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/alert.dart';

/// Permanent, on-device storage for alert history.
///
/// Alerts are kept in a JSON file in the app documents directory and stay
/// there until [delete] or [clear] is called — nothing here expires, trims,
/// or caps the list. Deleting an alert also deletes its snapshot image.
///
/// Design notes:
///  - Singleton, so AlertService and AppState share ONE write queue. Two
///    instances writing the same file could overwrite each other.
///  - Writes are queued (one at a time) and atomic (temp file + rename), so a
///    crash or kill mid-write can't leave a half-written history file.
///  - Image paths are stored as "alerts/<file>" relative to the documents
///    directory and resolved to absolute paths at load time. On iOS the
///    app's container path can change after an update, which would silently
///    break absolute paths saved in the file.
///  - One bad entry never discards the rest, and an unreadable file is moved
///    aside (not overwritten) so it can still be recovered.
class AlertStorageService {
  AlertStorageService._internal();
  static final AlertStorageService _instance = AlertStorageService._internal();
  factory AlertStorageService() => _instance;

  static const String _fileName = 'alert_history.json';

  Future<void> _queue = Future.value();
  List<Alert>? _cache; // newest first
  Directory? _docsDir;

  Future<Directory> _docs() async =>
      _docsDir ??= await getApplicationDocumentsDirectory();

  Future<File> _file() async => File('${(await _docs()).path}/$_fileName');

  /// Runs [op] after every previously queued operation has finished.
  /// A failing operation never blocks the ones queued behind it.
  Future<T> _enqueue<T>(Future<T> Function() op) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await op());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  // ── Public API ─────────────────────────────────────────────────────────

  /// All saved alerts, newest first.
  Future<List<Alert>> load() => _enqueue(() async {
        await _ensureLoaded();
        return List<Alert>.from(_cache!);
      });

  /// Saves a new alert. Adding an id that already exists is a no-op, so it's
  /// safe if more than one place tries to save the same alert.
  Future<void> add(Alert alert) => _enqueue(() async {
        await _ensureLoaded();
        if (_cache!.any((a) => a.id == alert.id)) return;
        _cache!.insert(0, alert);
        await _persist();
      });

  /// Saves many alerts with a single disk write (used to import alerts that
  /// older versions of the app saved elsewhere). Ids already stored are
  /// skipped. Snapshot paths are re-checked against the current documents
  /// directory, so old absolute paths still resolve if the file still exists.
  Future<void> addAll(List<Alert> alerts) => _enqueue(() async {
        await _ensureLoaded();
        final docsPath = (await _docs()).path;
        final existingIds = _cache!.map((a) => a.id).toSet();

        bool changed = false;
        for (final alert in alerts) {
          if (existingIds.contains(alert.id)) continue;
          _cache!.add(await _resolveImage(alert, docsPath));
          existingIds.add(alert.id);
          changed = true;
        }

        if (changed) {
          _cache!.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          await _persist();
        }
      });

  /// Permanently deletes one alert and its snapshot image.
  Future<void> delete(String id) => _enqueue(() async {
        await _ensureLoaded();
        final index = _cache!.indexWhere((a) => a.id == id);
        if (index < 0) return;
        final removed = _cache!.removeAt(index);
        await _persist(); // JSON first: if this fails, nothing is lost
        await _deleteImage(removed.imagePath);
      });

  /// Permanently deletes every alert and all their snapshot images.
  Future<void> clear() => _enqueue(() async {
        await _ensureLoaded();
        final removed = List<Alert>.from(_cache!);
        _cache!.clear();
        await _persist();
        for (final alert in removed) {
          await _deleteImage(alert.imagePath);
        }
      });

  // ── Internals ──────────────────────────────────────────────────────────

  Future<void> _ensureLoaded() async {
    if (_cache != null) return;

    final file = await _file();
    final docsPath = (await _docs()).path;

    if (!await file.exists()) {
      _cache = [];
      return;
    }

    List<Alert> loaded = [];
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List) throw const FormatException('root is not a list');

      int skipped = 0;
      for (final entry in decoded) {
        try {
          final alert = Alert.fromJson(Map<String, dynamic>.from(entry as Map));
          loaded.add(await _resolveImage(alert, docsPath));
        } catch (_) {
          skipped++;
        }
      }
      if (skipped > 0) {
        debugPrint('⚠️ AlertStorage: skipped $skipped unreadable alert entries');
      }
    } catch (e) {
      // The whole file is unreadable. Move it aside instead of letting the
      // next save overwrite it, so the data is still recoverable.
      debugPrint('❌ AlertStorage: history file unreadable ($e) — moving it aside');
      try {
        final aside = '${file.path}.corrupt.${DateTime.now().millisecondsSinceEpoch}';
        await file.rename(aside);
      } catch (_) {}
      loaded = [];
    }

    loaded.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    _cache = loaded;
  }

  Future<void> _persist() async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    final json = jsonEncode(_cache!.map(_toStoredJson).toList());
    await tmp.writeAsString(json, flush: true);
    await tmp.rename(file.path); // atomic replace
  }

  Map<String, dynamic> _toStoredJson(Alert alert) {
    final json = alert.toJson();
    final path = alert.imagePath;
    json['imagePath'] = path == null ? null : 'alerts/${_basename(path)}';
    return json;
  }

  Future<Alert> _resolveImage(Alert alert, String docsPath) async {
    final stored = alert.imagePath;
    if (stored == null) return alert;

    final absolute = '$docsPath/alerts/${_basename(stored)}';
    final exists = await File(absolute).exists();
    return Alert(
      id: alert.id,
      type: alert.type,
      confidence: alert.confidence,
      timestamp: alert.timestamp,
      // If the image file is gone, keep the alert but don't point at a
      // missing file (the UI would otherwise try to load it).
      imagePath: exists ? absolute : null,
    );
  }

  Future<void> _deleteImage(String? path) async {
    if (path == null) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (e) {
      debugPrint('⚠️ AlertStorage: could not delete image $path: $e');
    }
  }

  String _basename(String path) => path.split(RegExp(r'[\\/]')).last;
}
