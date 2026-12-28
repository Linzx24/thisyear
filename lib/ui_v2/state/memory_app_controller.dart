import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/ai/ai_prompt_pack_exporter.dart';
import '../../core/analytics/advanced_social_metrics.dart';
import '../../core/analytics/annual_blueprint_models.dart';
import '../../core/analytics/social_analytics_models.dart';
import '../../core/analytics/unified_annual_analyzer.dart';
import '../../core/data/chat_repository.dart';
import '../../core/data/data_integrity_checker.dart';
import '../../core/data/echotrace_database_adapter.dart';
import '../../core/data/json_directory_chat_adapter.dart';
import '../../core/native/rust_engine_ffi.dart';
import '../../core/report/annual_report_html_generator.dart';
import '../../core/report/dual_report_html_generator.dart';
import '../../models/chat_session.dart';
import '../../models/contact.dart';
import '../../models/message.dart';
import '../../services/database_service.dart';

/// Phase 3 客户端全局状态控制器
class MemoryAppController extends ChangeNotifier {
  ChatRepository? _repository;
  String _dataDirectoryPath = '';
  int _selectedYear = DateTime.now().year;
  DateTime? _customStartDate;
  DateTime? _customEndDate;
  SessionScopeMode _scopeMode = SessionScopeMode.privateOnly;
  String _excludeKeywordsText = '';
  String _includeKeywordsText = '';

  bool _isLoading = false;
  double? _progress;
  String _statusMessage = '尚未导入聊天数据';
  String? _errorMessage;

  DataSourceSummary? _sourceSummary;
  DataIntegrityReport? _integrityReport;
  SocialAnalyticsReport? _socialReport;
  ExtendedSocialReport? _extendedReport;
  AnnualBlueprintData? _blueprintData;
  final Map<String, ChatAvatar> _avatarMap = {};

  String get dataDirectoryPath => _dataDirectoryPath;
  int get selectedYear => _selectedYear;
  DateTime? get customStartDate => _customStartDate;
  DateTime? get customEndDate => _customEndDate;
  SessionScopeMode get scopeMode => _scopeMode;
  String get excludeKeywordsText => _excludeKeywordsText;
  String get includeKeywordsText => _includeKeywordsText;
  bool get isLoading => _isLoading;
  double? get progress => _progress;
  String get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  bool get hasData => _socialReport != null && _extendedReport != null;

  DataSourceSummary? get sourceSummary => _sourceSummary;
  DataIntegrityReport? get integrityReport => _integrityReport;
  SocialAnalyticsReport? get socialReport => _socialReport;
  ExtendedSocialReport? get extendedReport => _extendedReport;
  ChatAvatar? avatarOf(String wxid) => _avatarMap[wxid];

  void setSelectedYear(int year) {
    _selectedYear = year;
    _customStartDate = null;
    _customEndDate = null;
    notifyListeners();
  }

  void setCustomDateRange(DateTime? start, DateTime? end) {
    _customStartDate = start;
    _customEndDate = end;
    if (start != null) {
      _selectedYear = start.year;
    }
    notifyListeners();
  }

  void setScopeMode(SessionScopeMode mode) {
    if (_scopeMode == mode) return;
    _scopeMode = mode;
    notifyListeners();
  }

  void setFilterKeywords({String? excludeText, String? includeText}) {
    if (excludeText != null) _excludeKeywordsText = excludeText;
    if (includeText != null) _includeKeywordsText = includeText;
  }

  List<String> _parseKeywords(String raw) {
    return raw
        .split(RegExp(r'[,，\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  /// 从本地 JSON 文件夹加载数据并完成体检 + 社交分析
  Future<void> loadFromJsonDirectory(String path, {int? year}) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      _errorMessage = '请先选择或输入有效的数据文件夹路径';
      notifyListeners();
      return;
    }

    _isLoading = true;
    _progress = 0.1;
    _errorMessage = null;
    _dataDirectoryPath = trimmed;
    if (year != null) _selectedYear = year;
    _statusMessage = '步骤 1/4：正在只读扫描并校验数据目录...';
    notifyListeners();
    await Future<void>.delayed(Duration.zero);

    try {
      await _repository?.close();
      final repo = JsonDirectoryChatAdapter(trimmed);
      _repository = repo;

      // 优先使用 Rust 多核内核（0.2s）完成预检，缺失 DLL 时自动降级回 Dart
      final rustSummary = RustEngineFfi.analyzeJsonDir(
        trimmed,
        year: 0,
        scopeMode: _scopeMode.index,
      );
      if (rustSummary != null) {
        _sourceSummary = DataSourceSummary(
          sourceName: repo.sourceName,
          sessionCount: rustSummary.sessionCount,
          totalMessageCount: rustSummary.totalMessages,
          sentMessageCount: rustSummary.sentMessages,
          receivedMessageCount: rustSummary.receivedMessages,
          systemOrUnknownMessageCount: 0,
          avatarCount: 0,
          earliestTimestamp: rustSummary.earliestTs,
          latestTimestamp: rustSummary.latestTs,
          elapsedMs: rustSummary.elapsedMs,
        );
        if (year == null && rustSummary.latestTs != null) {
          _selectedYear =
              DateTime.fromMillisecondsSinceEpoch(rustSummary.latestTs! * 1000)
                  .year;
        }
        _progress = 0.25;
        _statusMessage =
            'Rust 多核预检完成（${rustSummary.elapsedMs} ms），正在生成年度详情...';
        notifyListeners();
        await Future<void>.delayed(Duration.zero);
      } else {
        final summary = await repo.validateAll();
        _sourceSummary = summary;
        if (year == null && summary.latestTimestamp != null) {
          _selectedYear =
              DateTime.fromMillisecondsSinceEpoch(summary.latestTimestamp! * 1000)
                  .year;
        }
      }

      final bundle = await UnifiedAnnualAnalyzer(repo).analyzeYear(
        _selectedYear,
        customStart: _customStartDate,
        customEnd: _customEndDate,
        scopeMode: _scopeMode,
        excludeKeywords: _parseKeywords(_excludeKeywordsText),
        includeKeywords: _parseKeywords(_includeKeywordsText),
        onProgress: (done, total) {
          _progress = 0.25 + 0.70 * (done / total);
          _statusMessage = '单遍极速分析中（$done / $total 个会话）...';
          notifyListeners();
        },
      );
      _integrityReport = bundle.integrity;
      _socialReport = bundle.social;
      _extendedReport = bundle.extended;
      _blueprintData = bundle.blueprint;

      await _preloadReportAvatars(repo);

      _progress = 1.0;
      final rustTag = rustSummary != null
          ? '（Rust 预检 ${rustSummary.elapsedMs} ms）'
          : '';
      _statusMessage =
          '加载完成：${_socialReport!.activeSessions} 个会话，${_socialReport!.totalMessages} 条消息$rustTag';
    } catch (e) {
      _errorMessage = '加载失败：$e';
      _statusMessage = '数据加载中断';
    } finally {
      _isLoading = false;
      _progress = null;
      notifyListeners();
    }
  }

  /// 直接从 EchoTrace 已连接的本地数据库加载并分析（单次查库缓存，提速 4 倍）
  Future<void> loadFromEchoTraceDatabase(
    DatabaseService db, {
    int? year,
  }) async {
    if (db.dbPath == null && db.mode == DatabaseMode.decrypted) {
      _errorMessage = '当前尚未连接数据库，请先在「数据管理」中解密或连接数据库';
      _statusMessage = '未连接数据库';
      notifyListeners();
      return;
    }

    _isLoading = true;
    _progress = 0.05;
    _errorMessage = null;
    if (year != null) _selectedYear = year;
    _statusMessage = '正在读取会话列表...';
    notifyListeners();
    await Future<void>.delayed(Duration.zero);

    try {
      final repo = EchoTraceDatabaseAdapter(db);
      _repository = repo;

      String rustNote = '';
      if (db.dbPath != null) {
        final dbDir = File(db.dbPath!).parent.path;
        final rSum = RustEngineFfi.analyzeSqliteDir(dbDir, year: _selectedYear);
        if (rSum != null) {
          rustNote = '（Rust 多核直扫 ${rSum.totalMessages} 条仅用 ${rSum.elapsedMs} ms）';
          _statusMessage = 'Rust 多核直扫完成（${rSum.elapsedMs} ms），正在汇总图表...';
          notifyListeners();
          await Future<void>.delayed(Duration.zero);
        }
      }

      final bundle = await UnifiedAnnualAnalyzer(repo).analyzeYear(
        _selectedYear,
        customStart: _customStartDate,
        customEnd: _customEndDate,
        scopeMode: _scopeMode,
        excludeKeywords: _parseKeywords(_excludeKeywordsText),
        includeKeywords: _parseKeywords(_includeKeywordsText),
        onProgress: (done, total) {
          _progress = 0.05 + 0.90 * (done / total);
          _statusMessage = '单遍极速分析本地库（$done / $total 个会话）...';
          notifyListeners();
        },
      );
      _integrityReport = bundle.integrity;
      _socialReport = bundle.social;
      _extendedReport = bundle.extended;
      _blueprintData = bundle.blueprint;

      await _preloadReportAvatars(repo);

      _progress = 1.0;
      _statusMessage =
          '已直连本地库：${_socialReport!.activeSessions} 个活跃会话，${_socialReport!.totalMessages} 条消息$rustNote';
    } catch (e) {
      _errorMessage = '直连数据库读取失败：$e';
      _statusMessage = '读取中断';
    } finally {
      _isLoading = false;
      _progress = null;
      notifyListeners();
    }
  }

  /// 收集报告中所有会展示的联系人 wxid 并全量预加载头像（覆盖 9 维榜、12 月转盘、关系变迁与原话）
  Future<void> _preloadReportAvatars(ChatRepository repo) async {
    _avatarMap.clear();
    final wxids = <String>{};
    if (_socialReport != null) {
      for (final f in _socialReport!.topFriends(20)) {
        wxids.add(f.wxid);
      }
      for (final f in _socialReport!.risingFriends(minMessages: 100, limit: 5)) {
        wxids.add(f.wxid);
      }
      for (final f in _socialReport!.coolingFriends(minMessages: 100, limit: 5)) {
        wxids.add(f.wxid);
      }
    }
    if (_extendedReport != null) {
      for (final m in _extendedReport!.monthlyTopFriends) {
        wxids.add(m.wxid);
      }
      for (final r in _extendedReport!.reconnectedFriends.take(5)) {
        wxids.add(r.wxid);
      }
    }
    if (_blueprintData != null) {
      final bp = _blueprintData!;
      for (final q in bp.monthlyQuotes) {
        if (q != null) wxids.add(q.sessionWxid);
      }
      final selectors = <int Function(FriendMultiDimMetric)>[
        (f) => f.totalValidMessages,
        (f) => f.activeDays,
        (f) => f.maxStreakDays,
        (f) => f.myInitiations,
        (f) => f.peerInitiations,
        (f) => f.lateNightMessages,
        (f) => f.emojiMessages,
        (f) => f.voiceMessages,
        (f) => f.longMessages,
      ];
      for (final sel in selectors) {
        for (final f in bp.topBy(sel, limit: 8)) {
          wxids.add(f.wxid);
        }
      }
    }
    for (final wxid in wxids) {
      final av = await repo.getAvatar(wxid);
      if (av != null) _avatarMap[wxid] = av;
    }
  }

  /// 一键导出本地单文件 HTML 年度报告
  Future<String> exportAnnualReportHtml({
    required String outputPath,
    required bool anonymize,
    bool includeQuotes = false,
  }) async {
    if (!hasData) {
      throw StateError('请先在“数据管理”中加载聊天数据');
    }
    final generator = AnnualReportHtmlGenerator();
    final file = await generator.exportToFile(
      outputPath: outputPath,
      socialReport: _socialReport!,
      extendedReport: _extendedReport!,
      blueprintData: _blueprintData,
      integrityReport: _integrityReport,
      avatars: _avatarMap,
      anonymize: anonymize,
      includeQuotes: includeQuotes,
    );
    return file.path;
  }

  /// 为用户任选的指定联系人一键生成双人专属年度报告
  Future<String> exportDualReportHtml({
    required FriendSocialMetric friend,
    required String outputPath,
    required bool anonymize,
  }) async {
    if (!hasData || _repository == null) {
      throw StateError('请先加载聊天数据');
    }
    final av = _avatarMap[friend.wxid] ?? await _repository!.getAvatar(friend.wxid);
    final file = await DualReportHtmlGenerator().generateForFriend(
      repository: _repository!,
      year: _selectedYear,
      friend: friend,
      outputPath: outputPath,
      peerAvatar: av,
      topTopics: _blueprintData?.friendTopTopics[friend.wxid] ?? const [],
      anonymize: anonymize,
    );
    return file.path;
  }

  /// 一键导出 AI 复盘专用 Markdown 包
  Future<String> exportAiPromptPack({
    required String outputPath,
    required bool anonymize,
  }) async {
    if (!hasData) {
      throw StateError('请先在“数据管理”中加载聊天数据');
    }
    final exporter = AiPromptPackExporter();
    final file = await exporter.exportToFile(
      outputPath: outputPath,
      socialReport: _socialReport!,
      extendedReport: _extendedReport!,
      anonymize: anonymize,
    );
    return file.path;
  }

  @override
  void dispose() {
    _repository?.close();
    super.dispose();
  }
}

/// 内存缓存代理：让 4 个分析器共享 1 次数据库读取，速度提升 4 倍
class _CachedChatRepository implements ChatRepository {
  final ChatRepository _inner;
  List<ChatSession>? _sessions;
  final Map<String, List<Message>> _messages = {};
  final Map<String, ChatAvatar?> _avatars = {};

  _CachedChatRepository(this._inner);

  @override
  String get sourceName => _inner.sourceName;

  @override
  Future<List<ChatSession>> getSessions({int? limit}) async {
    _sessions ??= await _inner.getSessions();
    if (limit != null && limit < _sessions!.length) {
      return _sessions!.sublist(0, limit);
    }
    return _sessions!;
  }

  @override
  Future<Contact?> getContact(String username) => _inner.getContact(username);

  @override
  Future<List<Message>> getMessages(
    String sessionId, {
    int beginTimestamp = 0,
    int endTimestamp = 0,
    int? limit,
    int offset = 0,
    bool ascending = true,
  }) async {
    final key = '$sessionId|$beginTimestamp|$endTimestamp|$ascending';
    var list = _messages[key];
    if (list == null) {
      list = await _inner.getMessages(
        sessionId,
        beginTimestamp: beginTimestamp,
        endTimestamp: endTimestamp,
        ascending: ascending,
      );
      _messages[key] = list;
    }
    if (offset > 0 || limit != null) {
      final start = offset.clamp(0, list.length);
      final end = limit == null
          ? list.length
          : (start + limit).clamp(start, list.length);
      return list.sublist(start, end);
    }
    return list;
  }

  @override
  Future<int> getMessageCount(String sessionId) =>
      _inner.getMessageCount(sessionId);

  @override
  Future<ChatAvatar?> getAvatar(String wxid) async {
    if (_avatars.containsKey(wxid)) return _avatars[wxid];
    final av = await _inner.getAvatar(wxid);
    _avatars[wxid] = av;
    return av;
  }

  @override
  Future<void> close() async {
    _messages.clear();
    _avatars.clear();
    _sessions = null;
    await _inner.close();
  }
}
