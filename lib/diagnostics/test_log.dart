import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../ui/launch_diagnostics.dart';

/// Local, human-readable BLE test diary ("测试记录").
///
/// Captures scan results, device selection, link attempts/errors, the GATT
/// layout that was found and throttled readings, so a test session beside the
/// vehicle can be reviewed afterwards. It never logs controller passwords,
/// account tokens, SMS codes or other credentials.
///
/// Stored only on this device as a text file in the app's Documents directory
/// (visible in the Files app because `UIFileSharingEnabled` is set), so the
/// same file can also be pulled over USB for analysis.
class TestLog extends ChangeNotifier {
  TestLog._();

  static final TestLog instance = TestLog._();

  static const String fileName = 'ev-readonly-test-log.txt';
  static const int maxLines = 1200;

  final List<String> _lines = <String>[];
  bool _loaded = false;
  String? _directory;
  Timer? _flushTimer;

  /// Complete log text (oldest first). Empty when nothing was recorded yet.
  String get allText => _lines.join('\n');

  List<String> get lines => List<String>.unmodifiable(_lines);
  int get count => _lines.length;
  bool get hasFile => _directory != null;
  String? get filePath => _directory == null ? null : '$_directory/$fileName';

  /// Resolves the native Documents directory once and loads earlier sessions.
  /// Without the native channel (widget tests / non-iOS) the log stays in
  /// memory only, which keeps tests self-contained.
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final dir = await diagnosticsChannel.invokeMethod<String>(
        'documentsPath',
      );
      if (dir == null || dir.trim().isEmpty) return;
      _directory = dir.trim();
      final file = File('$_directory/$fileName');
      if (await file.exists()) {
        final text = await file.readAsString();
        _lines.addAll(text.split('\n').where((line) => line.trim().isNotEmpty));
        _trim();
      }
      if (_lines.isNotEmpty) _scheduleFlush();
      notifyListeners();
    } catch (_) {
      // Keep an in-memory log only.
    }
  }

  /// Appends one line: `[yyyy-MM-dd HH:mm:ss.SSS] [category] message`.
  void add(String category, String message) {
    final line = '[${_stamp(DateTime.now())}] [$category] $message';
    _lines.add(line);
    _trim();
    _scheduleFlush();
    notifyListeners();
  }

  void _trim() {
    if (_lines.length > maxLines) {
      _lines.removeRange(0, _lines.length - maxLines);
    }
  }

  void _scheduleFlush() {
    if (_directory == null) return;
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(milliseconds: 900), () {
      unawaited(_flush());
    });
  }

  Future<void> _flush() async {
    final dir = _directory;
    if (dir == null) return;
    final content = '${_lines.join('\n')}\n';
    try {
      await File('$dir/$fileName').writeAsString(content, flush: true);
    } catch (_) {
      // Disk full / transient IO failure: keep the in-memory log usable.
    }
  }

  /// Writes any pending lines immediately (used before leaving the app).
  Future<void> flushNow() => _flush();

  /// Removes every recorded line and truncates the local file.
  Future<void> clear() async {
    _lines.clear();
    _flushTimer?.cancel();
    final dir = _directory;
    if (dir != null) {
      try {
        await File('$dir/$fileName').writeAsString('', flush: true);
      } catch (_) {}
    }
    notifyListeners();
  }

  static String _stamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    String three(int n) => n.toString().padLeft(3, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
        '${three(t.millisecond)}';
  }
}
