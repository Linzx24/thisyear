import '../data/chat_repository.dart';
import 'social_analytics_models.dart';

/// 社交分析核心引擎（纯业务逻辑，完全不依赖 UI 与底层数据库实现）
class SocialAnalyticsEngine {
  final ChatRepository repository;

  /// 判定一次“新对话发起”的最小静默间隔（默认 4 小时 = 14400 秒）
  final int initiationGapSeconds;

  SocialAnalyticsEngine(
    this.repository, {
    this.initiationGapSeconds = 4 * 3600,
  });

  /// 生成指定年份的全局社交分析报告
  Future<SocialAnalyticsReport> analyzeYear(
    int year, {
    void Function(int done, int total)? onProgress,
  }) async {
    final startTs =
        DateTime(year, 1, 1, 0, 0, 0).millisecondsSinceEpoch ~/ 1000;
    final endTs =
        DateTime(year, 12, 31, 23, 59, 59).millisecondsSinceEpoch ~/ 1000;

    final sessions = await repository.getSessions();
    final hourly = List<int>.filled(24, 0);
    final monthly = List<int>.filled(12, 0);
    final isLeap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);
    final daily = List<int>.filled(isLeap ? 366 : 365, 0);
    final yearStart = DateTime(year, 1, 1);
    final globalActiveDayKeys = <int>{};

    int totalMessages = 0;
    int totalSent = 0;
    int totalReceived = 0;
    int totalLateNight = 0;
    int totalMyInit = 0;
    int totalPeerInit = 0;

    final friendMetrics = <FriendSocialMetric>[];

    for (int sIdx = 0; sIdx < sessions.length; sIdx++) {
      final session = sessions[sIdx];
      if (onProgress != null && (sIdx % 10 == 0 || sIdx == sessions.length - 1)) {
        onProgress(sIdx + 1, sessions.length);
      }
      final wxid = session.username;
      final messages = await repository.getMessages(
        wxid,
        beginTimestamp: startTs,
        endTimestamp: endTs,
        ascending: true,
      );

      if (messages.isEmpty) continue;

      final friendMonthly = List<int>.filled(12, 0);
      final friendDayKeys = <int>{};

      int sent = 0;
      int recv = 0;
      int lateNight = 0;
      int myInit = 0;
      int peerInit = 0;
      int? lastTs;

      for (final msg in messages) {
        final ts = msg.createTime;
        if (ts <= 0) continue;

        final dt = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
        final dayKey = dt.year * 10000 + dt.month * 100 + dt.day;
        friendDayKeys.add(dayKey);
        globalActiveDayKeys.add(dayKey);

        hourly[dt.hour]++;
        monthly[dt.month - 1]++;
        friendMonthly[dt.month - 1]++;
        final dayIdx = DateTime(dt.year, dt.month, dt.day).difference(yearStart).inDays;
        if (dayIdx >= 0 && dayIdx < daily.length) {
          daily[dayIdx]++;
        }

        if (dt.hour >= 0 && dt.hour < 5) {
          lateNight++;
          totalLateNight++;
        }

        if (msg.isSend == 1) {
          sent++;
          totalSent++;
        } else if (msg.isSend == 0) {
          recv++;
          totalReceived++;
        }

        // 判定新对话发起
        if (msg.isSend == 0 || msg.isSend == 1) {
          if (lastTs == null || (ts - lastTs) >= initiationGapSeconds) {
            if (msg.isSend == 1) {
              myInit++;
              totalMyInit++;
            } else {
              peerInit++;
              totalPeerInit++;
            }
          }
          lastTs = ts;
        }
      }

      totalMessages += messages.length;

      final h1 = friendMonthly.sublist(0, 6).fold<int>(0, (a, b) => a + b);
      final h2 = friendMonthly.sublist(6, 12).fold<int>(0, (a, b) => a + b);
      final trend = _classifyTrend(h1, h2);
      final changeRate = h1 == 0
          ? (h2 > 0 ? 1.0 : 0.0)
          : (h2 - h1) / h1;

      final displayName = (session.displayName != null &&
              session.displayName!.trim().isNotEmpty)
          ? session.displayName!.trim()
          : wxid;

      friendMetrics.add(
        FriendSocialMetric(
          wxid: wxid,
          displayName: displayName,
          totalMessages: messages.length,
          sentMessages: sent,
          receivedMessages: recv,
          activeDays: friendDayKeys.length,
          maxStreakDays: _calcMaxStreak(friendDayKeys),
          myInitiations: myInit,
          peerInitiations: peerInit,
          monthlyCounts: friendMonthly,
          lateNightMessages: lateNight,
          trendType: trend,
          halfYearChangeRate: changeRate,
        ),
      );
    }

    friendMetrics.sort((a, b) => b.totalMessages.compareTo(a.totalMessages));

    return SocialAnalyticsReport(
      year: year,
      totalSessions: sessions.length,
      activeSessions: friendMetrics.length,
      totalMessages: totalMessages,
      totalSent: totalSent,
      totalReceived: totalReceived,
      totalActiveDays: globalActiveDayKeys.length,
      hourlyDistribution: hourly,
      monthlyDistribution: monthly,
      dailyDistribution: daily,
      lateNightMessages: totalLateNight,
      totalMyInitiations: totalMyInit,
      totalPeerInitiations: totalPeerInit,
      friends: friendMetrics,
    );
  }

  static RelationshipTrendType _classifyTrend(int h1, int h2) {
    if (h1 == 0 && h2 > 0) return RelationshipTrendType.newFriend;
    if (h1 > 0 && h2 == 0) return RelationshipTrendType.fadedOut;
    if (h1 == 0 && h2 == 0) return RelationshipTrendType.steady;
    final ratio = h2 / h1;
    if (ratio >= 1.5) return RelationshipTrendType.rising;
    if (ratio <= 0.5) return RelationshipTrendType.cooling;
    return RelationshipTrendType.steady;
  }

  static int _calcMaxStreak(Set<int> dayKeys) {
    if (dayKeys.isEmpty) return 0;
    final dates = dayKeys.map((k) {
      final y = k ~/ 10000;
      final m = (k % 10000) ~/ 100;
      final d = k % 100;
      return DateTime.utc(y, m, d);
    }).toList()
      ..sort();

    int maxStreak = 1;
    int current = 1;
    for (int i = 1; i < dates.length; i++) {
      final diff = dates[i].difference(dates[i - 1]).inDays;
      if (diff == 1) {
        current++;
        if (current > maxStreak) maxStreak = current;
      } else if (diff > 1) {
        current = 1;
      }
    }
    return maxStreak;
  }
}
