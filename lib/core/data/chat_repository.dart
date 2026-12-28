import '../../models/chat_session.dart';
import '../../models/contact.dart';
import '../../models/message.dart';

/// 头像数据模型（支持网络 URL 或本地 Base64）
class ChatAvatar {
  final String wxid;
  final String displayName;
  final String? base64Data;
  final String? url;

  const ChatAvatar({
    required this.wxid,
    required this.displayName,
    this.base64Data,
    this.url,
  });

  bool get hasImage =>
      (base64Data != null && base64Data!.isNotEmpty) ||
      (url != null && url!.isNotEmpty);
}

/// 数据源全量校验摘要（用于 Phase 0 数据接入验证与诊断）
class DataSourceSummary {
  final String sourceName;
  final int sessionCount;
  final int totalMessageCount;
  final int sentMessageCount;
  final int receivedMessageCount;
  final int systemOrUnknownMessageCount;
  final int avatarCount;
  final int? earliestTimestamp;
  final int? latestTimestamp;
  final int elapsedMs;
  final List<String> warnings;

  const DataSourceSummary({
    required this.sourceName,
    required this.sessionCount,
    required this.totalMessageCount,
    required this.sentMessageCount,
    required this.receivedMessageCount,
    required this.systemOrUnknownMessageCount,
    required this.avatarCount,
    required this.earliestTimestamp,
    required this.latestTimestamp,
    required this.elapsedMs,
    this.warnings = const [],
  });
}

/// 统一聊天数据仓库接口
///
/// 目的：将上层业务（社交分析、AI 个人复盘、隐私脱敏、年度报告渲染）
/// 与底层数据来源（EchoTrace DatabaseService / 导出 JSON 目录）彻底解耦。
abstract class ChatRepository {
  /// 数据源标识名称
  String get sourceName;

  /// 获取会话列表（按最近活跃时间倒序）
  Future<List<ChatSession>> getSessions({int? limit});

  /// 获取单个联系人信息
  Future<Contact?> getContact(String username);

  /// 获取指定会话的消息列表
  /// [beginTimestamp] / [endTimestamp] 为秒级时间戳，0 表示不限制
  Future<List<Message>> getMessages(
    String sessionId, {
    int beginTimestamp = 0,
    int endTimestamp = 0,
    int? limit,
    int offset = 0,
    bool ascending = true,
  });

  /// 获取指定会话的消息总数
  Future<int> getMessageCount(String sessionId);

  /// 获取指定 wxid 的头像信息
  Future<ChatAvatar?> getAvatar(String wxid);

  /// 释放底层资源
  Future<void> close();
}
