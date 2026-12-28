/// 消息类型分类与纯文本字数统计
class MessageTypeBreakdown {
  final int totalRecords; // 含系统消息的记录总量
  final int validMessages; // 有效收发消息量（isSend == 0 || 1）
  final int textMessages;
  final int totalTextChars; // 纯文本总字数（剔除 XML/系统标签）
  final int imageMessages; // localType == 3
  final int voiceMessages; // localType == 34
  final int videoMessages; // localType == 43
  final int emojiMessages; // localType == 47
  final int longMessages; // 纯文本 >= 50 字

  const MessageTypeBreakdown({
    required this.totalRecords,
    required this.validMessages,
    required this.textMessages,
    required this.totalTextChars,
    required this.imageMessages,
    required this.voiceMessages,
    required this.videoMessages,
    required this.emojiMessages,
    required this.longMessages,
  });
}

/// 单条代表性消息快照（严格绑定发送者、接收者与时间，杜绝张冠李戴）
class MessageEvidence {
  final String sessionWxid;
  final String sessionDisplayName;
  final int localId;
  final int createTime;
  final bool isFromMe;
  final String content;

  const MessageEvidence({
    required this.sessionWxid,
    required this.sessionDisplayName,
    required this.localId,
    required this.createTime,
    required this.isFromMe,
    required this.content,
  });
}

/// 单个好友的多维度统计条目（用于第 05 章 9 维 TOP 10 与第 09 章渐渐沉默的人）
class FriendMultiDimMetric {
  final String wxid;
  final String displayName;
  final int totalValidMessages;
  final int activeDays;
  final int maxStreakDays;
  final int myInitiations;
  final int peerInitiations;
  final int lateNightMessages;
  final int emojiMessages;
  final int voiceMessages;
  final int longMessages;
  final int firstTimestamp;
  final int lastTimestamp;
  final int peakMonth; // 1..12

  const FriendMultiDimMetric({
    required this.wxid,
    required this.displayName,
    required this.totalValidMessages,
    required this.activeDays,
    required this.maxStreakDays,
    required this.myInitiations,
    required this.peerInitiations,
    required this.lateNightMessages,
    required this.emojiMessages,
    required this.voiceMessages,
    required this.longMessages,
    required this.firstTimestamp,
    required this.lastTimestamp,
    required this.peakMonth,
  });
}

/// 特定语言表达统计（如“哈哈哈”“晚安”“谢谢”“好累”）
class ExpressionHabitStat {
  final String label;
  final int myCount;
  final int peerCount;
  final String? topTargetWxid;
  final String? topTargetName;
  final int topTargetCount;

  const ExpressionHabitStat({
    required this.label,
    required this.myCount,
    required this.peerCount,
    this.topTargetWxid,
    this.topTargetName,
    this.topTargetCount = 0,
  });
}

/// 话题月度热度统计
class TopicActivityStat {
  final String topicName;
  final int totalHits;
  final List<int> monthlyHits; // 12 months
  final String? topFriendWxid;
  final String? topFriendName;

  const TopicActivityStat({
    required this.topicName,
    required this.totalHits,
    required this.monthlyHits,
    this.topFriendWxid,
    this.topFriendName,
  });
}

/// M1 全口径年度蓝图数据包
class AnnualBlueprintData {
  final int year;
  final MessageTypeBreakdown breakdown;
  final int weekdayMessages;
  final int weekendMessages;
  final MessageEvidence? earliestMorningMsg; // 05:00-09:59 最早发出的消息
  final MessageEvidence? latestNightMsg; // 00:00-04:59 最晚发出的消息
  final MessageEvidence? longestMyMsg; // 我发出的最长纯文本消息
  final List<FriendMultiDimMetric> allFriends;
  final List<ExpressionHabitStat> expressionHabits;
  final List<TopicActivityStat> topics;

  /// 每月代表性原话（index 0..11 对应 1..12 月，可能为 null）
  final List<MessageEvidence?> monthlyQuotes;

  /// 每个联系人的高频话题排行（wxid -> [{topic, count}]）
  final Map<String, List<Map<String, dynamic>>> friendTopTopics;

  const AnnualBlueprintData({
    required this.year,
    required this.breakdown,
    required this.weekdayMessages,
    required this.weekendMessages,
    required this.earliestMorningMsg,
    required this.latestNightMsg,
    required this.longestMyMsg,
    required this.allFriends,
    required this.expressionHabits,
    required this.topics,
    this.monthlyQuotes = const [],
    this.friendTopTopics = const {},
  });

  List<FriendMultiDimMetric> topBy(int Function(FriendMultiDimMetric) selector,
      {int limit = 10}) {
    final copy = allFriends.where((f) => selector(f) > 0).toList()
      ..sort((a, b) => selector(b).compareTo(selector(a)));
    return copy.take(limit).toList();
  }
}
