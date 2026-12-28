import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _AnalyzeJsonDirNative = Pointer<Utf8> Function(
  Pointer<Utf8> dirPath,
  Int32 year,
  Int32 scopeMode,
);
typedef _AnalyzeJsonDirDart = Pointer<Utf8> Function(
  Pointer<Utf8> dirPath,
  int year,
  int scopeMode,
);
typedef _AnalyzeSqliteDirNative = Pointer<Utf8> Function(
  Pointer<Utf8> dirPath,
  Int32 year,
);
typedef _AnalyzeSqliteDirDart = Pointer<Utf8> Function(
  Pointer<Utf8> dirPath,
  int year,
);
typedef _FreeStringNative = Void Function(Pointer<Utf8> ptr);
typedef _FreeStringDart = void Function(Pointer<Utf8> ptr);

class RustFastSummary {
  final int sessionCount;
  final int totalMessages;
  final int sentMessages;
  final int receivedMessages;
  final int lateNightMessages;
  final int activeDays;
  final int? earliestTs;
  final int? latestTs;
  final int elapsedMs;

  const RustFastSummary({
    required this.sessionCount,
    required this.totalMessages,
    required this.sentMessages,
    required this.receivedMessages,
    required this.lateNightMessages,
    required this.activeDays,
    required this.earliestTs,
    required this.latestTs,
    required this.elapsedMs,
  });
}

/// Rust 多核并行加速内核（thisyear_core.dll）FFI 桥接
///
/// 若本地缺少 thisyear_core.dll，自动返回 null 并优雅降级至纯 Dart 引擎。
class RustEngineFfi {
  static DynamicLibrary? _lib;
  static bool _loadAttempted = false;

  static DynamicLibrary? _ensureLib() {
    if (_loadAttempted) return _lib;
    _loadAttempted = true;
    if (!Platform.isWindows) return null;
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final candidates = [
        '$exeDir\\thisyear_core.dll',
        'thisyear_core.dll',
      ];
      for (final path in candidates) {
        if (File(path).existsSync()) {
          _lib = DynamicLibrary.open(path);
          return _lib;
        }
      }
    } catch (_) {}
    return null;
  }

  static bool get isAvailable => _ensureLib() != null;

  /// 调用 Rust Rayon 多核引擎在亚秒级完成 JSON 目录全量预检
  static RustFastSummary? analyzeJsonDir(
    String dirPath, {
    int year = 0,
    int scopeMode = 0,
  }) {
    final lib = _ensureLib();
    if (lib == null) return null;

    final analyzeFn = lib
        .lookup<NativeFunction<_AnalyzeJsonDirNative>>('analyze_json_dir_c')
        .asFunction<_AnalyzeJsonDirDart>();
    final freeFn = lib
        .lookup<NativeFunction<_FreeStringNative>>('free_rust_string')
        .asFunction<_FreeStringDart>();

    final pathPtr = dirPath.toNativeUtf8();
    Pointer<Utf8>? resultPtr;
    try {
      resultPtr = analyzeFn(pathPtr, year, scopeMode);
      if (resultPtr == nullptr) return null;
      final rawJson = resultPtr.toDartString();
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic> || decoded.containsKey('error')) {
        return null;
      }
      return RustFastSummary(
        sessionCount: (decoded['session_count'] as num?)?.toInt() ?? 0,
        totalMessages: (decoded['total_messages'] as num?)?.toInt() ?? 0,
        sentMessages: (decoded['sent_messages'] as num?)?.toInt() ?? 0,
        receivedMessages: (decoded['received_messages'] as num?)?.toInt() ?? 0,
        lateNightMessages: (decoded['late_night_messages'] as num?)?.toInt() ?? 0,
        activeDays: (decoded['active_days'] as num?)?.toInt() ?? 0,
        earliestTs: (decoded['earliest_ts'] as num?)?.toInt(),
        latestTs: (decoded['latest_ts'] as num?)?.toInt(),
        elapsedMs: (decoded['elapsed_ms'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    } finally {
      calloc.free(pathPtr);
      if (resultPtr != null && resultPtr != nullptr) {
        freeFn(resultPtr);
      }
    }
  }

  /// 调用 Rust rusqlite + Rayon 多核直扫解密后的 SQLite 目录
  static RustFastSummary? analyzeSqliteDir(String dirPath, {required int year}) {
    final lib = _ensureLib();
    if (lib == null) return null;

    final analyzeFn = lib
        .lookup<NativeFunction<_AnalyzeSqliteDirNative>>('analyze_sqlite_dir_c')
        .asFunction<_AnalyzeSqliteDirDart>();
    final freeFn = lib
        .lookup<NativeFunction<_FreeStringNative>>('free_rust_string')
        .asFunction<_FreeStringDart>();

    final pathPtr = dirPath.toNativeUtf8();
    Pointer<Utf8>? resultPtr;
    try {
      resultPtr = analyzeFn(pathPtr, year);
      if (resultPtr == nullptr) return null;
      final rawJson = resultPtr.toDartString();
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic> || decoded.containsKey('error')) {
        return null;
      }
      return RustFastSummary(
        sessionCount: (decoded['session_count'] as num?)?.toInt() ?? 0,
        totalMessages: (decoded['total_messages'] as num?)?.toInt() ?? 0,
        sentMessages: (decoded['sent_messages'] as num?)?.toInt() ?? 0,
        receivedMessages: (decoded['received_messages'] as num?)?.toInt() ?? 0,
        lateNightMessages: (decoded['late_night_messages'] as num?)?.toInt() ?? 0,
        activeDays: (decoded['active_days'] as num?)?.toInt() ?? 0,
        earliestTs: (decoded['earliest_ts'] as num?)?.toInt(),
        latestTs: (decoded['latest_ts'] as num?)?.toInt(),
        elapsedMs: (decoded['elapsed_ms'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    } finally {
      calloc.free(pathPtr);
      if (resultPtr != null && resultPtr != nullptr) {
        freeFn(resultPtr);
      }
    }
  }
}
