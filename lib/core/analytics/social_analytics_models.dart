/// 关系变化趋势分类
enum RelationshipTrendType {
  rising, // 越聊越近（下半年明显高于上半年）
  cooling, // 慢慢淡了（下半年明显低于上半年）
  steady, // 细水长流（全年较稳定）
  newFriend, // 下半年新认识/新活跃
  fadedOut, // 上半年活跃，下半年几乎断联
}

/// 单个好友的社交分析指标
class FriendSocialMetric {
  final String wxid;
  final String displayName;
  final int totalMessages;
  final int sentMessages;
  final int receivedMessages;
  final int activeDays;
  final int maxStreakDays;

  /// 主动发起对话次数（间隔 >= 4 小时后的首条消息）
  final int myInitiations;
  final int peerInitiations;

  /// 每月消息数（index 0 = 1月, index 11 = 12月）
  final List<int> monthlyCounts;

  /// 深夜消息数（00:00 - 04:59）
  final int lateNightMessages;

  /// 关系变化趋势
  final RelationshipTrendType trendType;

  /// 下半年相对上半年的变化率（-1.0 ~ +∞）
  final double halfYearChangeRate;

  const FriendSocialMetric({
    required this.wxid,
    required this.displayName,
    required this.totalMessages,
    required this.sentMessages,
    required this.receivedMessages,
    required this.activeDays,
    required this.maxStreakDays,
    required this.myInitiations,
    required this.peerInitiations,
    required this.monthlyCounts,
    required this.lateNightMessages,
    required this.trendType,
    required this.halfYearChangeRate,
  });

  /// 我方消息占比
  double get myMessageRatio =>
      totalMessages == 0 ? 0.0 : sentMessages / totalMessages;

  /// 我方主动发起对话比例
  double get myInitiationRatio {
    final total = myInitiations + peerInitiations;
    return total == 0 ? 0.5 : myInitiations / total;
  }
}

/// 全局年度社交分析报告
class SocialAnalyticsReport {
  final int year;
  final int totalSessions;
  final int activeSessions;
  final int totalMessages;
  final int totalSent;
  final int totalReceived;
  final int totalActiveDays;

  /// 24 小时消息分布（index 0..23）
  final List<int> hourlyDistribution;

  /// 12 个月总消息分布（index 0..11）
  final List<int> monthlyDistribution;

  /// 全年每日消息分布（index 0 = 1月1日）
  final List<int> dailyDistribution;

  /// 深夜消息总数（00:00 - 04:59）
  final int lateNightMessages;

  /// 全局主动发起比例
  final int totalMyInitiations;
  final int totalPeerInitiations;

  /// 按总消息数降序排列的好友指标列表
  final List<FriendSocialMetric> friends;

  const SocialAnalyticsReport({
    required this.year,
    required this.totalSessions,
    required this.activeSessions,
    required this.totalMessages,
    required this.totalSent,
    required this.totalReceived,
    required this.totalActiveDays,
    required this.hourlyDistribution,
    required this.monthlyDistribution,
    this.dailyDistribution = const [],
    required this.lateNightMessages,
    required this.totalMyInitiations,
    required this.totalPeerInitiations,
    required this.friends,
  });

  double get globalMyInitiationRatio {
    final total = totalMyInitiations + totalPeerInitiations;
    return total == 0 ? 0.5 : totalMyInitiations / total;
  }

  /// 常联系 Top N
  List<FriendSocialMetric> topFriends([int count = 10]) =>
      friends.take(count).toList();

  /// 升温最明显的好友（至少有一定消息基数）
  List<FriendSocialMetric> risingFriends({int minMessages = 100, int limit = 5}) {
    final list = friends
        .where(
          (f) =>
              f.totalMessages >= minMessages &&
              (f.trendType == RelationshipTrendType.rising ||
                  f.trendType == RelationshipTrendType.newFriend),
        )
        .toList()
      ..sort((a, b) => b.halfYearChangeRate.compareTo(a.halfYearChangeRate));
    return list.take(limit).toList();
  }

  /// 降温/渐行渐远的好友
  List<FriendSocialMetric> coolingFriends({int minMessages = 100, int limit = 5}) {
    final list = friends
        .where(
          (f) =>
              f.totalMessages >= minMessages &&
              (f.trendType == RelationshipTrendType.cooling ||
                  f.trendType == RelationshipTrendType.fadedOut),
        )
        .toList()
      ..sort((a, b) => a.halfYearChangeRate.compareTo(b.halfYearChangeRate));
    return list.take(limit).toList();
  }
}
