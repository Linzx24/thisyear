import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/chat_session.dart';
import '../../models/contact.dart';
import '../../models/message.dart';
import '../../services/database_service.dart';
import 'chat_repository.dart';

/// EchoTrace DatabaseService 适配器
///
/// 复用 EchoTrace v3.0.2 原有的实时/解密数据库读取能力，
/// 向上层统一暴露 ChatRepository 接口。
class EchoTraceDatabaseAdapter implements ChatRepository {
  final DatabaseService _db;

  EchoTraceDatabaseAdapter(this._db);

  @override
  String get sourceName => 'EchoTraceDatabase(${_db.mode.name})';

  @override
  Future<List<ChatSession>> getSessions({int? limit}) {
    return _db.getSessions(limit: limit);
  }

  @override
  Future<Contact?> getContact(String username) async {
    try {
      return await _db.getContact(username);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<Message>> getMessages(
    String sessionId, {
    int beginTimestamp = 0,
    int endTimestamp = 0,
    int? limit,
    int offset = 0,
    bool ascending = true,
  }) async {
    if (beginTimestamp > 0 || endTimestamp > 0) {
      // 优先走专为年度报告优化的批量轻量查询通道（跳过大字段与冗余表扫描）
      if (_db.mode == DatabaseMode.decrypted && offset == 0 && limit == null) {
        try {
          final sources = await _db.prepareBulkMessageQuerySources(sessionId);
          if (sources.isNotEmpty) {
            final list = await _db.queryMessagesLiteFromSources(
              sources,
              beginTimestamp,
              endTimestamp,
              localTypes: const {1, 3, 34, 43, 47},
              includePackedInfoData: false,
            );
            return ascending ? list : list.reversed.toList();
          }
        } catch (_) {
          // 降级到标准查询
        }
      }

      final list = await _db.getMessagesByDate(
        sessionId,
        beginTimestamp,
        endTimestamp,
        ascending: ascending,
      );
      if (offset > 0 || limit != null) {
        final start = offset.clamp(0, list.length);
        final end = limit == null
            ? list.length
            : (start + limit).clamp(start, list.length);
        return list.sublist(start, end);
      }
      return list;
    }

    final list = await _db.getMessages(
      sessionId,
      limit: limit ?? 1000000,
      offset: offset,
    );
    if (ascending) {
      return list.reversed.toList();
    }
    return list;
  }

  @override
  Future<int> getMessageCount(String sessionId) {
    return _db.getMessageCount(sessionId);
  }

  @override
  Future<ChatAvatar?> getAvatar(String wxid) async {
    try {
      final urls = await _db.getAvatarUrls([wxid]);
      final url = urls[wxid] ?? '';
      if (url.isEmpty) return null;
      String? base64Data;
      if (url.startsWith('http://') || url.startsWith('https://')) {
        try {
          final resp = await http
              .get(Uri.parse(url))
              .timeout(const Duration(seconds: 4));
          if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
            base64Data = base64Encode(resp.bodyBytes);
          }
        } catch (_) {}
      }
      return ChatAvatar(
        wxid: wxid,
        displayName: wxid,
        base64Data: base64Data,
        url: url,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> close() async {
    // DatabaseService 生命周期通常由 AppState 统一管理，此处不强制关闭全局连接
  }
}
