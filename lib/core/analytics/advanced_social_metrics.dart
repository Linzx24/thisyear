import '../data/chat_repository.dart';

/// 回复时间分布统计（口径：仅统计对方发来消息后 12 小时内我方首次回复的间隔）
class ResponseTimeStats {
  final int sampleCount;
  final int medianSeconds;
  final int within1Min; // < 60s（秒回）
  final int within5Min; // 1 ~ 5m
  final int within30Min; // 5 ~ 30m
  final int within2Hours; // 30m ~ 2h
  final int within12Hours; // 2h ~ 12h

  const ResponseTimeStats({
    required this.sampleCount,
    required this.medianSeconds,
    required this.within1Min,
    required this.within5Min,
    required this.within30Min,
    required this.within2Hours,
    required this.within12Hours,
  });

  double get instantReplyRatio =>
      sampleCount == 0 ? 0.0 : within1Min / sampleCount;
}

/// 每月最常联系的人
class MonthlyTopFriend {
  final int month; // 1..12
  final String wxid;
  final String displayName;
  final int messageCount;

  const MonthlyTopFriend({
    required this.month,
    required this.wxid,
    required this.displayName,
    required this.messageCount,
  });
}

/// 久别重逢的联系人（口径：两次聊天间隔 >= minSilenceDays 天，且重逢后至少有 minPostMessages 条互动）
class ReconnectedFriend {
  final String wxid;
  final String displayName;
  final int silenceDays;
  final DateTime lastContactBeforeGap;
  final DateTime reconnectedDate;
  final int messagesAfterReconnect;

  const ReconnectedFriend({
    required this.wxid,
    required this.displayName,
    required this.silenceDays,
    required this.lastContactBeforeGap,
    required this.reconnectedDate,
    required this.messagesAfterReconnect,
  });
}

/// 单日最高聊天记录
class PeakDayRecord {
  final DateTime date;
  final int totalMessages;
  final String? topFriendWxid;
  final String? topFriendName;
  final int topFriendMessages;

  const PeakDayRecord({
    required this.date,
    required this.totalMessages,
    this.topFriendWxid,
    this.topFriendName,
    this.topFriendMessages = 0,
  });
}

/// 高频口头禅/短语
class CatchphraseItem {
  final String phrase;
  final int count;

  const CatchphraseItem({required this.phrase, required this.count});
}

/// Phase 1 扩展社交分析结果
class ExtendedSocialReport {
  final int year;
  final ResponseTimeStats myResponseTime;
  final List<MonthlyTopFriend> monthlyTopFriends;
  final List<ReconnectedFriend> reconnectedFriends;
  final PeakDayRecord? peakDay;
  final List<CatchphraseItem> myCatchphrases;

  const ExtendedSocialReport({
    required this.year,
    required this.myResponseTime,
    required this.monthlyTopFriends,
    required this.reconnectedFriends,
    required this.peakDay,
    required this.myCatchphrases,
  });
}

/// Phase 1 扩展社交分析器（回复时间、每月Top1、久别重逢、单日峰值、年度口头禅）
class ExtendedSocialAnalyzer {
  final ChatRepository repository;
  final int maxReplyWindowSeconds;
  final int reconnectSilenceDays;
  final int reconnectMinMessages;

  ExtendedSocialAnalyzer(
    this.repository, {
    this.maxReplyWindowSeconds = 12 * 3600,
    this.reconnectSilenceDays = 60,
    this.reconnectMinMessages = 10,
  });

  static const Set<String> _stopPhrases = {
    '好的',
    '好',
    '嗯',
    '嗯嗯',
    '哦',
    '哦哦',
    '行',
    '可以',
    '收到',
    '谢谢',
    '哈哈',
    '哈哈哈',
    '哈哈哈哈',
    '是的',
    '没有',
    '不是',
    'ok',
    'OK',
    '1',
    '？',
    '?',
  };

  Future<ExtendedSocialReport> analyzeYear(
    int year, {
    void Function(int done, int total)? onProgress,
  }) async {
    final startTs =
        DateTime(year, 1, 1, 0, 0, 0).millisecondsSinceEpoch ~/ 1000;
    final endTs =
        DateTime(year, 12, 31, 23, 59, 59).millisecondsSinceEpoch ~/ 1000;

    final sessions = await repository.getSessions();

    final replyIntervals = <int>[];
    // month (1..12) -> wxid -> count
    final monthlyFriendCounts = <int, Map<String, int>>{
      for (int m = 1; m <= 12; m++) m: <String, int>{},
    };
    final wxidToName = <String, String>{};
    // dayKey (yyyyMMdd) -> wxid -> count
    final dailyFriendCounts = <int, Map<String, int>>{};
    final reconnected = <ReconnectedFriend>[];
    final phraseCounts = <String, int>{};

    for (int sIdx = 0; sIdx < sessions.length; sIdx++) {
      final session = sessions[sIdx];
      if (onProgress != null && (sIdx % 10 == 0 || sIdx == sessions.length - 1)) {
        onProgress(sIdx + 1, sessions.length);
      }
      final wxid = session.username;
      final name = (session.displayName != null &&
              session.displayName!.trim().isNotEmpty)
          ? session.displayName!.trim()
          : wxid;
      wxidToName[wxid] = name;

      final messages = await repository.getMessages(
        wxid,
        beginTimestamp: startTs,
        endTimestamp: endTs,
        ascending: true,
      );
      if (messages.isEmpty) continue;

      int? lastPeerTs;
      int? prevTs;
      int bestGapSeconds = 0;
      int? bestGapStartTs;
      int? bestGapEndTs;
      int bestGapEndIndex = -1;

      for (int i = 0; i < messages.length; i++) {
        final m = messages[i];
        final ts = m.createTime;
        if (ts <= 0) continue;

        final dt = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
        final dayKey = dt.year * 10000 + dt.month * 100 + dt.day;

        monthlyFriendCounts[dt.month]![wxid] =
            (monthlyFriendCounts[dt.month]![wxid] ?? 0) + 1;

        final dayMap = dailyFriendCounts.putIfAbsent(dayKey, () => {});
        dayMap[wxid] = (dayMap[wxid] ?? 0) + 1;

        // 回复时间统计（对方发消息 -> 我方首次回复）
        if (m.isSend == 0) {
          lastPeerTs ??= ts;
        } else if (m.isSend == 1 && lastPeerTs != null) {
          final gap = ts - lastPeerTs;
          if (gap >= 0 && gap <= maxReplyWindowSeconds) {
            replyIntervals.add(gap);
          }
          lastPeerTs = null;
        }

        // 久别重逢检测
        if (prevTs != null) {
          final gap = ts - prevTs;
          if (gap > bestGapSeconds) {
            bestGapSeconds = gap;
            bestGapStartTs = prevTs;
            bestGapEndTs = ts;
            bestGapEndIndex = i;
          }
        }
        prevTs = ts;

        // 提取我方短文本口头禅（localType == 1 文本消息，过滤表情代码与纯标点）
        if (m.isSend == 1 && m.localType == 1) {
          final text = m.messageContent.trim();
          final hasChineseOrAlpha = RegExp(r'[\u4e00-\u9fa5A-Za-z]').hasMatch(text);
          if (text.length >= 2 &&
              text.length <= 10 &&
              hasChineseOrAlpha &&
              !text.contains('[') &&
              !text.contains(']') &&
              !text.startsWith('<') &&
              !text.startsWith('http') &&
              !_stopPhrases.contains(text)) {
            phraseCounts[text] = (phraseCounts[text] ?? 0) + 1;
          }
        }
      }

      final silenceDays = bestGapSeconds ~/ 86400;
      if (silenceDays >= reconnectSilenceDays &&
          bestGapStartTs != null &&
          bestGapEndTs != null) {
        final postCount = messages.length - bestGapEndIndex;
        if (postCount >= reconnectMinMessages) {
          reconnected.add(
            ReconnectedFriend(
              wxid: wxid,
              displayName: name,
              silenceDays: silenceDays,
              lastContactBeforeGap: DateTime.fromMillisecondsSinceEpoch(
                bestGapStartTs * 1000,
              ),
              reconnectedDate: DateTime.fromMillisecondsSinceEpoch(
                bestGapEndTs * 1000,
              ),
              messagesAfterReconnect: postCount,
            ),
          );
        }
      }
    }

    reconnected.sort((a, b) => b.silenceDays.compareTo(a.silenceDays));

    // 汇总每月 Top 1
    final monthlyTop = <MonthlyTopFriend>[];
    for (int m = 1; m <= 12; m++) {
      final map = monthlyFriendCounts[m]!;
      if (map.isEmpty) continue;
      final best = map.entries.reduce((a, b) => a.value >= b.value ? a : b);
      monthlyTop.add(
        MonthlyTopFriend(
          month: m,
          wxid: best.key,
          displayName: wxidToName[best.key] ?? best.key,
          messageCount: best.value,
        ),
      );
    }

    // 汇总单日最高聊天量
    PeakDayRecord? peakDay;
    int maxDayTotal = 0;
    for (final entry in dailyFriendCounts.entries) {
      final total = entry.value.values.fold<int>(0, (a, b) => a + b);
      if (total > maxDayTotal) {
        maxDayTotal = total;
        final topEntry = entry.value.entries
            .reduce((a, b) => a.value >= b.value ? a : b);
        final k = entry.key;
        peakDay = PeakDayRecord(
          date: DateTime(k ~/ 10000, (k % 10000) ~/ 100, k % 100),
          totalMessages: total,
          topFriendWxid: topEntry.key,
          topFriendName: wxidToName[topEntry.key] ?? topEntry.key,
          topFriendMessages: topEntry.value,
        );
      }
    }

    // 汇总年度口头禅 Top 20
    final sortedPhrases = phraseCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final catchphrases = sortedPhrases
        .take(20)
        .map((e) => CatchphraseItem(phrase: e.key, count: e.value))
        .toList();

    return ExtendedSocialReport(
      year: year,
      myResponseTime: _buildResponseStats(replyIntervals),
      monthlyTopFriends: monthlyTop,
      reconnectedFriends: reconnected,
      peakDay: peakDay,
      myCatchphrases: catchphrases,
    );
  }

  static ResponseTimeStats _buildResponseStats(List<int> intervals) {
    if (intervals.isEmpty) {
      return const ResponseTimeStats(
        sampleCount: 0,
        medianSeconds: 0,
        within1Min: 0,
        within5Min: 0,
        within30Min: 0,
        within2Hours: 0,
        within12Hours: 0,
      );
    }
    intervals.sort();
    final median = intervals[intervals.length ~/ 2];
    int w1 = 0, w5 = 0, w30 = 0, w2h = 0, w12h = 0;
    for (final s in intervals) {
      if (s < 60) {
        w1++;
      } else if (s < 300) {
        w5++;
      } else if (s < 1800) {
        w30++;
      } else if (s < 7200) {
        w2h++;
      } else {
        w12h++;
      }
    }
    return ResponseTimeStats(
      sampleCount: intervals.length,
      medianSeconds: median,
      within1Min: w1,
      within5Min: w5,
      within30Min: w30,
      within2Hours: w2h,
      within12Hours: w12h,
    );
  }
}
