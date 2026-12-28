import '../data/chat_repository.dart';
import '../data/data_integrity_checker.dart';
import 'advanced_social_metrics.dart';
import 'annual_blueprint_models.dart';
import 'social_analytics_models.dart';

/// 统计会话范围模式
enum SessionScopeMode {
  privateOnly('仅私聊（推荐）'),
  groupOnly('仅群聊'),
  all('私聊 + 群聊');

  final String label;
  const SessionScopeMode(this.label);
}

/// 四合一单遍扫描打包结果
class UnifiedAnnualBundle {
  final DataIntegrityReport integrity;
  final SocialAnalyticsReport social;
  final ExtendedSocialReport extended;
  final AnnualBlueprintData blueprint;

  const UnifiedAnnualBundle({
    required this.integrity,
    required this.social,
    required this.extended,
    required this.blueprint,
  });
}

/// 四合一单遍流式年度分析引擎
///
/// 相比分别运行 4 个独立分析器：
/// - 数据库/文件仅读取 1 遍；
/// - 38.9 万条消息仅循环 1 遍；
/// - 逐会话流式处理、用完即释放，大幅降低内存峰值并显著提速。
class UnifiedAnnualAnalyzer {
  final ChatRepository repository;
  final int initiationGapSeconds;
  final int maxReplyWindowSeconds;
  final int reconnectSilenceDays;
  final int reconnectMinMessages;
  final int minTimeGapDays;

  UnifiedAnnualAnalyzer(
    this.repository, {
    this.initiationGapSeconds = 4 * 3600,
    this.maxReplyWindowSeconds = 12 * 3600,
    this.reconnectSilenceDays = 60,
    this.reconnectMinMessages = 10,
    this.minTimeGapDays = 5,
  });

  static const Set<String> _stopPhrases = {
    '好的', '好', '嗯', '嗯嗯', '哦', '哦哦', '行', '可以', '收到', '谢谢',
    '哈哈', '哈哈哈', '哈哈哈哈', '是的', '没有', '不是', 'ok', 'OK', '1', '？', '?',
  };

  static const Map<String, List<String>> _expressionRules = {
    '哈哈哈': ['哈哈', '笑死'],
    '晚安': ['晚安', '早点睡', '好梦'],
    '谢谢': ['谢谢', '感谢', '多谢'],
    '好累': ['好累', '太累', '累死', '困死'],
    '加油': ['加油', '冲冲冲', '你可以的'],
    '没事': ['没事', '没关系', '别担心'],
    '抱歉': ['抱歉', '不好意思', '对不起'],
  };

  static const Map<String, List<String>> _topicRules = {
    'AI 与编程': ['代码', 'python', 'flutter', '模型', 'claude', 'gpt', 'ai', 'bug', 'github', '写代码'],
    '学习与考试': ['考试', '复习', '论文', '作业', '上课', '成绩', '答辩', 'ddl'],
    '工作与实习': ['实习', '面试', 'offer', '加班', '老板', '开会', '项目', '简历'],
    '量化与市场': ['量化', '回测', '因子', '股票', '基金', '行情', '策略', '收益'],
    '吃饭与碰面': ['吃饭', '干饭', '聚餐', '火锅', '奶茶', '咖啡', '见面', '约饭'],
    '旅行与出行': ['旅游', '旅行', '机票', '高铁', '酒店', '出发', '风景', '攻略'],
    '游戏与娱乐': ['开黑', '游戏', '电影', '看剧', '王者', 'steam', '音乐', '演唱会'],
    '运动与健身': ['跑步', '健身', '打球', '篮球', '羽毛球', '游泳', '锻炼'],
  };

  static final RegExp _hasWordChar = RegExp(r'[\u4e00-\u9fa5A-Za-z]');

  Future<UnifiedAnnualBundle> analyzeYear(
    int year, {
    DateTime? customStart,
    DateTime? customEnd,
    SessionScopeMode scopeMode = SessionScopeMode.privateOnly,
    List<String> excludeKeywords = const [],
    List<String> includeKeywords = const [],
    void Function(int done, int total)? onProgress,
  }) async {
    final effectiveStart = customStart ?? DateTime(year, 1, 1, 0, 0, 0);
    final effectiveEnd = customEnd != null
        ? DateTime(customEnd.year, customEnd.month, customEnd.day, 23, 59, 59)
        : DateTime(year, 12, 31, 23, 59, 59);
    final startTs = effectiveStart.millisecondsSinceEpoch ~/ 1000;
    final endTs = effectiveEnd.millisecondsSinceEpoch ~/ 1000;
    final yearStart = DateTime(year, 1, 1);
    final isLeap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);

    final rawSessions = await repository.getSessions();
    final sessions = rawSessions.where((s) {
      final wxid = s.username;
      final name = (s.displayName ?? '').trim();
      // 自动过滤文件传输助手、微信团队、公众号等非真人会话
      if (wxid == 'filehelper' ||
          wxid == 'weixin' ||
          wxid == 'fmessage' ||
          wxid == 'medianote' ||
          wxid == 'newsapp' ||
          wxid.startsWith('gh_')) {
        return false;
      }

      // 显式排除优先
      if (excludeKeywords.isNotEmpty &&
          excludeKeywords.any((kw) =>
              kw.isNotEmpty && (name.contains(kw) || wxid.contains(kw)))) {
        return false;
      }

      // 显式白名单包含（例如仅私聊模式下额外加入某个核心小群）
      if (includeKeywords.isNotEmpty &&
          includeKeywords.any((kw) =>
              kw.isNotEmpty && (name.contains(kw) || wxid.contains(kw)))) {
        return true;
      }

      final isGroup = wxid.endsWith('@chatroom') || s.type == 1;
      return switch (scopeMode) {
        SessionScopeMode.privateOnly => !isGroup,
        SessionScopeMode.groupOnly => isGroup,
        SessionScopeMode.all => true,
      };
    }).toList();
    final totalSessions = sessions.length;

    // 全局统计累加器
    final hourly = List<int>.filled(24, 0);
    final monthly = List<int>.filled(12, 0);
    final daily = List<int>.filled(isLeap ? 366 : 365, 0);
    final globalActiveDates = <DateTime>{};

    int totalRecords = 0, validMessages = 0;
    int totalSent = 0, totalReceived = 0, totalLateNight = 0;
    int totalMyInit = 0, totalPeerInit = 0;
    int duplicateCount = 0, invalidTsCount = 0;
    int textMessages = 0, totalTextChars = 0;
    int imageMessages = 0, voiceMessages = 0, videoMessages = 0;
    int emojiMessages = 0, longMessages = 0;
    int weekdayMsgs = 0, weekendMsgs = 0;

    final replyIntervals = <int>[];
    final phraseCounts = <String, int>{};
    final wxidToName = <String, String>{};
    final dailyFriendCounts = <int, Map<String, int>>{};
    final monthlyFriendCounts = <int, Map<String, int>>{
      for (int m = 1; m <= 12; m++) m: <String, int>{},
    };
    final monthlyPerFriendQuote = <int, Map<String, MessageEvidence>>{
      for (int m = 0; m < 12; m++) m: <String, MessageEvidence>{},
    };
    final monthlyPerFriendQuoteScore = <int, Map<String, int>>{
      for (int m = 0; m < 12; m++) m: <String, int>{},
    };
    final monthlyQuotes = List<MessageEvidence?>.filled(12, null);
    final monthlyQuoteScores = List<int>.filled(12, -1);

    final expMy = <String, int>{for (final k in _expressionRules.keys) k: 0};
    final expPeer = <String, int>{for (final k in _expressionRules.keys) k: 0};
    final expTarget = <String, Map<String, int>>{
      for (final k in _expressionRules.keys) k: <String, int>{},
    };
    final topicMonthly = <String, List<int>>{
      for (final k in _topicRules.keys) k: List<int>.filled(12, 0),
    };
    final topicFriend = <String, Map<String, int>>{
      for (final k in _topicRules.keys) k: <String, int>{},
    };

    MessageEvidence? earliestMorning;
    int earliestMorningSec = 24 * 3600;
    MessageEvidence? latestNight;
    int latestNightSec = -1;
    MessageEvidence? longestMyMsg;

    final socialFriends = <FriendSocialMetric>[];
    final multiDimFriends = <FriendMultiDimMetric>[];
    final reconnected = <ReconnectedFriend>[];

    for (int sIdx = 0; sIdx < totalSessions; sIdx++) {
      final session = sessions[sIdx];
      if (onProgress != null && (sIdx % 10 == 0 || sIdx == totalSessions - 1)) {
        onProgress(sIdx + 1, totalSessions);
        await Future<void>.delayed(Duration.zero);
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

      final seenKeys = <int>{};
      final fMonthly = List<int>.filled(12, 0);
      final fDayKeys = <int>{};

      int fValid = 0, fSent = 0, fRecv = 0;
      int fMyInit = 0, fPeerInit = 0;
      int fLate = 0, fEmoji = 0, fVoice = 0, fLong = 0;
      int firstTs = 0, lastTs = 0;
      int? prevValidTs;
      int? lastPeerTs;
      int? prevAnyTs;
      int bestGapSeconds = 0;
      int? bestGapStartTs;
      int? bestGapEndTs;
      int bestGapEndIndex = -1;

      for (int i = 0; i < messages.length; i++) {
        final m = messages[i];
        totalRecords++;
        final ts = m.createTime;
        if (ts <= 0) {
          invalidTsCount++;
          continue;
        }

        // 轻量去重哈希检查
        final dupHash = Object.hash(ts, m.isSend, m.localType, m.messageContent);
        if (!seenKeys.add(dupHash)) {
          duplicateCount++;
        }

        final dt = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
        final dayKey = dt.year * 10000 + dt.month * 100 + dt.day;
        globalActiveDates.add(DateTime.utc(dt.year, dt.month, dt.day));
        fDayKeys.add(dayKey);

        hourly[dt.hour]++;
        monthly[dt.month - 1]++;
        fMonthly[dt.month - 1]++;
        final dayIdx = DateTime(dt.year, dt.month, dt.day).difference(yearStart).inDays;
        if (dayIdx >= 0 && dayIdx < daily.length) {
          daily[dayIdx]++;
        }

        monthlyFriendCounts[dt.month]![wxid] =
            (monthlyFriendCounts[dt.month]![wxid] ?? 0) + 1;
        final dayMap = dailyFriendCounts.putIfAbsent(dayKey, () => {});
        dayMap[wxid] = (dayMap[wxid] ?? 0) + 1;

        if (prevAnyTs != null) {
          final gap = ts - prevAnyTs;
          if (gap > bestGapSeconds) {
            bestGapSeconds = gap;
            bestGapStartTs = prevAnyTs;
            bestGapEndTs = ts;
            bestGapEndIndex = i;
          }
        }
        prevAnyTs = ts;

        if (m.isSend != 0 && m.isSend != 1) continue;

        validMessages++;
        fValid++;
        if (firstTs == 0 || ts < firstTs) firstTs = ts;
        if (ts > lastTs) lastTs = ts;

        if (dt.weekday >= 6) {
          weekendMsgs++;
        } else {
          weekdayMsgs++;
        }

        if (dt.hour >= 0 && dt.hour < 5) {
          fLate++;
          totalLateNight++;
        }

        if (m.isSend == 1) {
          fSent++;
          totalSent++;
          if (lastPeerTs != null) {
            final gap = ts - lastPeerTs;
            if (gap >= 0 && gap <= maxReplyWindowSeconds) {
              replyIntervals.add(gap);
            }
            lastPeerTs = null;
          }
        } else {
          fRecv++;
          totalReceived++;
          lastPeerTs ??= ts;
        }

        if (prevValidTs == null || (ts - prevValidTs) >= initiationGapSeconds) {
          if (m.isSend == 1) {
            fMyInit++;
            totalMyInit++;
          } else {
            fPeerInit++;
            totalPeerInit++;
          }
        }
        prevValidTs = ts;

        switch (m.localType) {
          case 1:
            textMessages++;
            final clean = m.messageContent.trim();
            if (clean.isNotEmpty && !clean.startsWith('<')) {
              totalTextChars += clean.length;
              if (clean.length >= 50) {
                longMessages++;
                fLong++;
              }
              if (m.isSend == 1) {
                // 口头禅
                if (clean.length >= 2 &&
                    clean.length <= 10 &&
                    _hasWordChar.hasMatch(clean) &&
                    !clean.contains('[') &&
                    !clean.contains(']') &&
                    !clean.startsWith('http') &&
                    !_stopPhrases.contains(clean)) {
                  phraseCounts[clean] = (phraseCounts[clean] ?? 0) + 1;
                }

                // 最早/最晚/最长消息
                final secOfDay = dt.hour * 3600 + dt.minute * 60 + dt.second;
                if (dt.hour >= 5 && dt.hour < 10 && secOfDay < earliestMorningSec) {
                  earliestMorningSec = secOfDay;
                  earliestMorning = MessageEvidence(
                    sessionWxid: wxid,
                    sessionDisplayName: name,
                    localId: m.localId,
                    createTime: ts,
                    isFromMe: true,
                    content: clean,
                  );
                }
                if (dt.hour >= 0 && dt.hour < 5 && secOfDay > latestNightSec) {
                  latestNightSec = secOfDay;
                  latestNight = MessageEvidence(
                    sessionWxid: wxid,
                    sessionDisplayName: name,
                    localId: m.localId,
                    createTime: ts,
                    isFromMe: true,
                    content: clean,
                  );
                }
                if (longestMyMsg == null ||
                    clean.length > longestMyMsg.content.length) {
                  longestMyMsg = MessageEvidence(
                    sessionWxid: wxid,
                    sessionDisplayName: name,
                    localId: m.localId,
                    createTime: ts,
                    isFromMe: true,
                    content: clean,
                  );
                }

                // 每月代表原话候选
                if (clean.length >= 14 &&
                    clean.length <= 65 &&
                    !clean.contains('http') &&
                    !clean.contains('<?xml')) {
                  final mIdx = dt.month - 1;
                  final score = (clean.contains('。') ||
                          clean.contains('，') ||
                          clean.contains('！') ||
                          clean.contains('？')
                      ? 20
                      : 0) +
                      (35 - (clean.length - 30).abs());
                  final ev = MessageEvidence(
                    sessionWxid: wxid,
                    sessionDisplayName: name,
                    localId: m.localId,
                    createTime: ts,
                    isFromMe: true,
                    content: clean,
                  );
                  if (score > (monthlyPerFriendQuoteScore[mIdx]![wxid] ?? -1)) {
                    monthlyPerFriendQuoteScore[mIdx]![wxid] = score;
                    monthlyPerFriendQuote[mIdx]![wxid] = ev;
                  }
                  if (score > monthlyQuoteScores[mIdx]) {
                    monthlyQuoteScores[mIdx] = score;
                    monthlyQuotes[mIdx] = ev;
                  }
                }
              }

              final lower = clean.toLowerCase();
              for (final entry in _expressionRules.entries) {
                if (entry.value.any((kw) => lower.contains(kw))) {
                  if (m.isSend == 1) {
                    expMy[entry.key] = expMy[entry.key]! + 1;
                    expTarget[entry.key]![wxid] =
                        (expTarget[entry.key]![wxid] ?? 0) + 1;
                  } else {
                    expPeer[entry.key] = expPeer[entry.key]! + 1;
                  }
                }
              }
              if (clean.length <= 250) {
                for (final entry in _topicRules.entries) {
                  if (entry.value.any((kw) => lower.contains(kw))) {
                    topicMonthly[entry.key]![dt.month - 1]++;
                    topicFriend[entry.key]![wxid] =
                        (topicFriend[entry.key]![wxid] ?? 0) + 1;
                  }
                }
              }
            }
            break;
          case 3:
            imageMessages++;
            break;
          case 34:
            voiceMessages++;
            fVoice++;
            break;
          case 43:
            videoMessages++;
            break;
          case 47:
            emojiMessages++;
            fEmoji++;
            break;
        }
      }

      // 久别重逢判定
      final silenceDays = bestGapSeconds ~/ 86400;
      if (silenceDays >= reconnectSilenceDays &&
          bestGapStartTs != null &&
          bestGapEndTs != null &&
          (messages.length - bestGapEndIndex) >= reconnectMinMessages) {
        reconnected.add(
          ReconnectedFriend(
            wxid: wxid,
            displayName: name,
            silenceDays: silenceDays,
            lastContactBeforeGap:
                DateTime.fromMillisecondsSinceEpoch(bestGapStartTs * 1000),
            reconnectedDate:
                DateTime.fromMillisecondsSinceEpoch(bestGapEndTs * 1000),
            messagesAfterReconnect: messages.length - bestGapEndIndex,
          ),
        );
      }

      final streak = _calcMaxStreak(fDayKeys);
      final h1 = fMonthly.sublist(0, 6).fold<int>(0, (a, b) => a + b);
      final h2 = fMonthly.sublist(6, 12).fold<int>(0, (a, b) => a + b);
      final trend = _classifyTrend(h1, h2);
      final changeRate = h1 == 0 ? (h2 > 0 ? 1.0 : 0.0) : (h2 - h1) / h1;

      socialFriends.add(
        FriendSocialMetric(
          wxid: wxid,
          displayName: name,
          totalMessages: messages.length,
          sentMessages: fSent,
          receivedMessages: fRecv,
          activeDays: fDayKeys.length,
          maxStreakDays: streak,
          myInitiations: fMyInit,
          peerInitiations: fPeerInit,
          monthlyCounts: fMonthly,
          lateNightMessages: fLate,
          trendType: trend,
          halfYearChangeRate: changeRate,
        ),
      );

      if (fValid > 0) {
        int peakM = 1, maxMVal = -1;
        for (int i = 0; i < 12; i++) {
          if (fMonthly[i] > maxMVal) {
            maxMVal = fMonthly[i];
            peakM = i + 1;
          }
        }
        multiDimFriends.add(
          FriendMultiDimMetric(
            wxid: wxid,
            displayName: name,
            totalValidMessages: fValid,
            activeDays: fDayKeys.length,
            maxStreakDays: streak,
            myInitiations: fMyInit,
            peerInitiations: fPeerInit,
            lateNightMessages: fLate,
            emojiMessages: fEmoji,
            voiceMessages: fVoice,
            longMessages: fLong,
            firstTimestamp: firstTs,
            lastTimestamp: lastTs,
            peakMonth: peakM,
          ),
        );
      }
    }

    // 汇总排序
    socialFriends.sort((a, b) => b.totalMessages.compareTo(a.totalMessages));
    reconnected.sort((a, b) => b.silenceDays.compareTo(a.silenceDays));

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
      final topQuote = monthlyPerFriendQuote[m - 1]![best.key];
      if (topQuote != null) {
        monthlyQuotes[m - 1] = topQuote;
      }
    }

    PeakDayRecord? peakDay;
    int maxDayTotal = 0;
    for (final entry in dailyFriendCounts.entries) {
      final total = entry.value.values.fold<int>(0, (a, b) => a + b);
      if (total > maxDayTotal) {
        maxDayTotal = total;
        final topEntry =
            entry.value.entries.reduce((a, b) => a.value >= b.value ? a : b);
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

    final sortedPhrases = phraseCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final catchphrases = sortedPhrases
        .take(20)
        .map((e) => CatchphraseItem(phrase: e.key, count: e.value))
        .toList();

    final expressionHabits = _expressionRules.keys.map((label) {
      final tmap = expTarget[label]!;
      String? topWxid;
      int topCnt = 0;
      for (final e in tmap.entries) {
        if (e.value > topCnt) {
          topCnt = e.value;
          topWxid = e.key;
        }
      }
      return ExpressionHabitStat(
        label: label,
        myCount: expMy[label]!,
        peerCount: expPeer[label]!,
        topTargetWxid: topWxid,
        topTargetName: topWxid == null ? null : wxidToName[topWxid],
        topTargetCount: topCnt,
      );
    }).toList()
      ..sort((a, b) => b.myCount.compareTo(a.myCount));

    final topics = _topicRules.keys.map((name) {
      final mList = topicMonthly[name]!;
      final total = mList.fold<int>(0, (a, b) => a + b);
      final fmap = topicFriend[name]!;
      String? topWxid;
      int topCnt = 0;
      for (final e in fmap.entries) {
        if (e.value > topCnt) {
          topCnt = e.value;
          topWxid = e.key;
        }
      }
      return TopicActivityStat(
        topicName: name,
        totalHits: total,
        monthlyHits: mList,
        topFriendWxid: topWxid,
        topFriendName: topWxid == null ? null : wxidToName[topWxid],
      );
    }).toList()
      ..sort((a, b) => b.totalHits.compareTo(a.totalHits));

    final friendTopTopics = <String, List<Map<String, dynamic>>>{};
    for (final f in multiDimFriends) {
      final list = <Map<String, dynamic>>[];
      for (final entry in topicFriend.entries) {
        final cnt = entry.value[f.wxid] ?? 0;
        if (cnt > 0) list.add({'t': entry.key, 'c': cnt});
      }
      list.sort((a, b) => (b['c'] as int).compareTo(a['c'] as int));
      if (list.isNotEmpty) friendTopTopics[f.wxid] = list.take(4).toList();
    }

    return UnifiedAnnualBundle(
      integrity: DataIntegrityReport(
        totalSessions: totalSessions,
        totalMessages: totalRecords,
        duplicateMessageCount: duplicateCount,
        invalidTimestampCount: invalidTsCount,
        missingAvatarSessionCount: 0,
        timeGaps: _findTimeGaps(globalActiveDates, minTimeGapDays),
      ),
      social: SocialAnalyticsReport(
        year: year,
        totalSessions: totalSessions,
        activeSessions: socialFriends.length,
        totalMessages: totalRecords,
        totalSent: totalSent,
        totalReceived: totalReceived,
        totalActiveDays: globalActiveDates.length,
        hourlyDistribution: hourly,
        monthlyDistribution: monthly,
        dailyDistribution: daily,
        lateNightMessages: totalLateNight,
        totalMyInitiations: totalMyInit,
        totalPeerInitiations: totalPeerInit,
        friends: socialFriends,
      ),
      extended: ExtendedSocialReport(
        year: year,
        myResponseTime: _buildResponseStats(replyIntervals),
        monthlyTopFriends: monthlyTop,
        reconnectedFriends: reconnected,
        peakDay: peakDay,
        myCatchphrases: catchphrases,
      ),
      blueprint: AnnualBlueprintData(
        year: year,
        breakdown: MessageTypeBreakdown(
          totalRecords: totalRecords,
          validMessages: validMessages,
          textMessages: textMessages,
          totalTextChars: totalTextChars,
          imageMessages: imageMessages,
          voiceMessages: voiceMessages,
          videoMessages: videoMessages,
          emojiMessages: emojiMessages,
          longMessages: longMessages,
        ),
        weekdayMessages: weekdayMsgs,
        weekendMessages: weekendMsgs,
        earliestMorningMsg: earliestMorning,
        latestNightMsg: latestNight,
        longestMyMsg: longestMyMsg,
        allFriends: multiDimFriends,
        expressionHabits: expressionHabits,
        topics: topics,
        monthlyQuotes: monthlyQuotes,
        friendTopTopics: friendTopTopics,
      ),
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
    final dates = dayKeys
        .map((k) => DateTime.utc(k ~/ 10000, (k % 10000) ~/ 100, k % 100))
        .toList()
      ..sort();
    int maxS = 1, cur = 1;
    for (int i = 1; i < dates.length; i++) {
      final d = dates[i].difference(dates[i - 1]).inDays;
      if (d == 1) {
        cur++;
        if (cur > maxS) maxS = cur;
      } else if (d > 1) {
        cur = 1;
      }
    }
    return maxS;
  }

  static List<TimeGapIssue> _findTimeGaps(
    Set<DateTime> activeDates,
    int minGapDays,
  ) {
    if (activeDates.length < 2) return const [];
    final sorted = activeDates.toList()..sort();
    final gaps = <TimeGapIssue>[];
    for (int i = 1; i < sorted.length; i++) {
      final diff = sorted[i].difference(sorted[i - 1]).inDays - 1;
      if (diff >= minGapDays) {
        gaps.add(
          TimeGapIssue(
            startDate: sorted[i - 1].add(const Duration(days: 1)),
            endDate: sorted[i].subtract(const Duration(days: 1)),
            missingDays: diff,
          ),
        );
      }
    }
    return gaps;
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
