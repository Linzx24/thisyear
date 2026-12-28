import 'dart:convert';
import 'dart:io';

import '../../models/chat_session.dart';
import '../../models/contact.dart';
import '../../models/message.dart';
import 'chat_repository.dart';

/// 基于 EchoTrace 导出 JSON 目录的只读数据适配器
///
/// 适用场景：
/// 1. Phase 0 真机全量数据接入验证与算法调试；
/// 2. 用户导入历史导出的年度备份目录进行跨年复盘。
class JsonDirectoryChatAdapter implements ChatRepository {
  final Directory directory;

  bool _indexed = false;
  final Map<String, File> _sessionFileMap = {};
  final Map<String, ChatSession> _sessionCache = {};
  final Map<String, Contact> _contactCache = {};
  final Map<String, ChatAvatar> _avatarCache = {};
  final Map<String, int> _messageCountCache = {};

  JsonDirectoryChatAdapter(String directoryPath)
      : directory = Directory(directoryPath);

  @override
  String get sourceName => 'JsonDirectory(${directory.path})';

  Future<void> _ensureIndexed() async {
    if (_indexed) return;
    if (!await directory.exists()) {
      throw FileSystemException('JSON 数据目录不存在', directory.path);
    }

    final entities = directory
        .listSync(followLinks: false)
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.json'))
        .toList();

    for (final file in entities) {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) continue;

      final sessionMap = decoded['session'];
      if (sessionMap is! Map<String, dynamic>) continue;

      final wxid = (sessionMap['wxid'] ?? '').toString();
      if (wxid.isEmpty) continue;

      final displayName = (sessionMap['displayName'] ?? '').toString();
      final nickname = (sessionMap['nickname'] ?? '').toString();
      final remark = (sessionMap['remark'] ?? '').toString();
      final typeStr = (sessionMap['type'] ?? '').toString();
      final isGroup = typeStr.contains('群') || wxid.endsWith('@chatroom');
      final lastTs = _asInt(sessionMap['lastTimestamp']);
      final msgCount = _asInt(sessionMap['messageCount']);

      final session = ChatSession(
        username: wxid,
        type: isGroup ? 1 : 0,
        unreadCount: 0,
        unreadFirstMsgSrvId: 0,
        isHidden: 0,
        summary: '',
        draft: '',
        status: 0,
        lastTimestamp: lastTs,
        sortTimestamp: lastTs,
        lastClearUnreadTimestamp: 0,
        lastMsgLocalId: 0,
        lastMsgType: 0,
        lastMsgSubType: 0,
        lastMsgSender: '',
        lastSenderDisplayName: '',
      )..displayName = displayName.isNotEmpty
          ? displayName
          : (remark.isNotEmpty ? remark : nickname);

      _sessionFileMap[wxid] = file;
      _sessionCache[wxid] = session;
      _messageCountCache[wxid] = msgCount;

      _contactCache[wxid] = Contact(
        id: 0,
        username: wxid,
        localType: isGroup ? 1 : 0,
        alias: '',
        encryptUsername: '',
        flag: 0,
        deleteFlag: 0,
        verifyFlag: 0,
        remark: remark,
        remarkQuanPin: '',
        remarkPinYinInitial: '',
        nickName: nickname,
        pinYinInitial: '',
        quanPin: '',
        bigHeadUrl: '',
        smallHeadUrl: '',
        headImgMd5: '',
        chatRoomNotify: 0,
        isInChatRoom: 0,
        description: '',
        extraBuffer: const [],
        chatRoomType: 0,
      );

      final avatars = decoded['avatars'];
      if (avatars is Map<String, dynamic>) {
        for (final entry in avatars.entries) {
          final val = entry.value;
          if (val is Map<String, dynamic>) {
            _avatarCache.putIfAbsent(
              entry.key,
              () => ChatAvatar(
                wxid: entry.key,
                displayName: (val['displayName'] ?? '').toString(),
                base64Data: val['base64']?.toString(),
              ),
            );
          }
        }
      }
    }

    _indexed = true;
  }

  @override
  Future<List<ChatSession>> getSessions({int? limit}) async {
    await _ensureIndexed();
    final list = _sessionCache.values.toList()
      ..sort((a, b) => b.lastTimestamp.compareTo(a.lastTimestamp));
    if (limit != null && limit < list.length) {
      return list.sublist(0, limit);
    }
    return list;
  }

  @override
  Future<Contact?> getContact(String username) async {
    await _ensureIndexed();
    return _contactCache[username];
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
    await _ensureIndexed();
    final file = _sessionFileMap[sessionId];
    if (file == null) return const [];

    final raw = await file.readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return const [];

    final rawMessages = decoded['messages'];
    if (rawMessages is! List) return const [];

    final result = <Message>[];
    for (final item in rawMessages) {
      if (item is! Map<String, dynamic>) continue;
      final ts = _asInt(item['createTime']);
      if (beginTimestamp > 0 && ts < beginTimestamp) continue;
      if (endTimestamp > 0 && ts > endTimestamp) continue;

      final content = (item['content'] ?? '').toString();
      result.add(
        Message(
          localId: _asInt(item['localId']),
          serverId: 0,
          localType: _asInt(item['localType']),
          sortSeq: ts,
          realSenderId: 0,
          createTime: ts,
          status: 0,
          uploadStatus: 0,
          downloadStatus: 0,
          serverSeq: 0,
          originSource: 0,
          source: (item['source'] ?? '').toString(),
          messageContent: content,
          compressContent: '',
          packedInfoData: const [],
          isSend: item['isSend'] == null ? null : _asInt(item['isSend']),
          senderUsername: item['senderUsername']?.toString(),
          parsedContent: content,
        ),
      );
    }

    result.sort(
      (a, b) => ascending
          ? a.createTime.compareTo(b.createTime)
          : b.createTime.compareTo(a.createTime),
    );

    if (offset > 0 || limit != null) {
      final start = offset.clamp(0, result.length);
      final end = limit == null
          ? result.length
          : (start + limit).clamp(start, result.length);
      return result.sublist(start, end);
    }
    return result;
  }

  @override
  Future<int> getMessageCount(String sessionId) async {
    await _ensureIndexed();
    return _messageCountCache[sessionId] ?? 0;
  }

  @override
  Future<ChatAvatar?> getAvatar(String wxid) async {
    await _ensureIndexed();
    return _avatarCache[wxid];
  }

  /// 执行全量数据校验，返回统计摘要（用于 Phase 0 数据接入验证）
  Future<DataSourceSummary> validateAll() async {
    final sw = Stopwatch()..start();
    await _ensureIndexed();

    int totalMessages = 0;
    int sentCount = 0;
    int receivedCount = 0;
    int otherCount = 0;
    int? earliestTs;
    int? latestTs;
    final warnings = <String>[];

    for (final entry in _sessionFileMap.entries) {
      final wxid = entry.key;
      final messages = await getMessages(wxid, ascending: true);
      final declaredCount = _messageCountCache[wxid] ?? 0;
      if (declaredCount != messages.length) {
        warnings.add(
          '会话 $wxid 声明消息数($declaredCount) 与实际解析数(${messages.length}) 不一致',
        );
      }

      totalMessages += messages.length;
      for (final m in messages) {
        if (m.isSend == 1) {
          sentCount++;
        } else if (m.isSend == 0) {
          receivedCount++;
        } else {
          otherCount++;
        }

        if (m.createTime > 0) {
          if (earliestTs == null || m.createTime < earliestTs) {
            earliestTs = m.createTime;
          }
          if (latestTs == null || m.createTime > latestTs) {
            latestTs = m.createTime;
          }
        }
      }
    }

    sw.stop();
    return DataSourceSummary(
      sourceName: sourceName,
      sessionCount: _sessionCache.length,
      totalMessageCount: totalMessages,
      sentMessageCount: sentCount,
      receivedMessageCount: receivedCount,
      systemOrUnknownMessageCount: otherCount,
      avatarCount: _avatarCache.length,
      earliestTimestamp: earliestTs,
      latestTimestamp: latestTs,
      elapsedMs: sw.elapsedMilliseconds,
      warnings: warnings,
    );
  }

  @override
  Future<void> close() async {
    _sessionFileMap.clear();
    _sessionCache.clear();
    _contactCache.clear();
    _avatarCache.clear();
    _messageCountCache.clear();
    _indexed = false;
  }

  static int _asInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString()) ?? 0;
  }
}
