import '../data/chat_repository.dart';
import 'annual_blueprint_models.dart';

/// M1 全口径本地确定性统计引擎
class AnnualBlueprintAnalyzer {
  final ChatRepository repository;
  final int initiationGapSeconds;

  AnnualBlueprintAnalyzer(
    this.repository, {
    this.initiationGapSeconds = 4 * 3600,
  });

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

  Future<AnnualBlueprintData> analyzeYear(
    int year, {
    void Function(int done, int total)? onProgress,
  }) async {
    final startTs =
        DateTime(year, 1, 1, 0, 0, 0).millisecondsSinceEpoch ~/ 1000;
    final endTs =
        DateTime(year, 12, 31, 23, 59, 59).millisecondsSinceEpoch ~/ 1000;

    final sessions = await repository.getSessions();

    int totalRecords = 0;
    int validMessages = 0;
    int textMessages = 0;
    int totalTextChars = 0;
    int imageMessages = 0;
    int voiceMessages = 0;
    int videoMessages = 0;
    int emojiMessages = 0;
    int longMessages = 0;
    int weekdayMsgs = 0;
    int weekendMsgs = 0;

    MessageEvidence? earliestMorning;
    int earliestMorningSecOfDay = 24 * 3600;
    MessageEvidence? latestNight;
    int latestNightSecOfDay = -1;
    MessageEvidence? longestMyMsg;
    final monthlyQuotes = List<MessageEvidence?>.filled(12, null);
    final monthlyQuoteScores = List<int>.filled(12, -1);
    // 记录每个月每个联系人的候选最佳原话，最终优先取当月 Top 1 联系人的原话
    final monthlyPerFriendQuote = <int, Map<String, MessageEvidence>>{
      for (int m = 0; m < 12; m++) m: <String, MessageEvidence>{},
    };
    final monthlyPerFriendQuoteScore = <int, Map<String, int>>{
      for (int m = 0; m < 12; m++) m: <String, int>{},
    };
    final monthlyPerFriendCount = <int, Map<String, int>>{
      for (int m = 0; m < 12; m++) m: <String, int>{},
    };

    final allFriends = <FriendMultiDimMetric>[];
    final wxidToName = <String, String>{};

    // expression -> myCount, peerCount, targetCounts
    final expMy = <String, int>{for (final k in _expressionRules.keys) k: 0};
    final expPeer = <String, int>{for (final k in _expressionRules.keys) k: 0};
    final expTarget = <String, Map<String, int>>{
      for (final k in _expressionRules.keys) k: <String, int>{},
    };

    // topic -> monthlyHits, friendHits
    final topicMonthly = <String, List<int>>{
      for (final k in _topicRules.keys) k: List<int>.filled(12, 0),
    };
    final topicFriend = <String, Map<String, int>>{
      for (final k in _topicRules.keys) k: <String, int>{},
    };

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

      final dayKeys = <int>{};
      final fMonthly = List<int>.filled(12, 0);
      int fValid = 0, fMyInit = 0, fPeerInit = 0;
      int fLate = 0, fEmoji = 0, fVoice = 0, fLong = 0;
      int firstTs = 0, lastTs = 0;
      int? prevValidTs;

      for (final m in messages) {
        totalRecords++;
        final ts = m.createTime;
        if (ts <= 0) continue;
        if (m.isSend != 0 && m.isSend != 1) continue;

        validMessages++;
        fValid++;
        if (firstTs == 0 || ts < firstTs) firstTs = ts;
        if (ts > lastTs) lastTs = ts;

        final dt = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
        dayKeys.add(dt.year * 10000 + dt.month * 100 + dt.day);
        fMonthly[dt.month - 1]++;
        monthlyPerFriendCount[dt.month - 1]![wxid] =
            (monthlyPerFriendCount[dt.month - 1]![wxid] ?? 0) + 1;

        if (dt.weekday >= 6) {
          weekendMsgs++;
        } else {
          weekdayMsgs++;
        }

        if (dt.hour >= 0 && dt.hour < 5) {
          fLate++;
        }

        if (prevValidTs == null || (ts - prevValidTs) >= initiationGapSeconds) {
          if (m.isSend == 1) {
            fMyInit++;
          } else {
            fPeerInit++;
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
                // 最早/最晚发出消息
                final secOfDay = dt.hour * 3600 + dt.minute * 60 + dt.second;
                if (dt.hour >= 5 &&
                    dt.hour < 10 &&
                    secOfDay < earliestMorningSecOfDay) {
                  earliestMorningSecOfDay = secOfDay;
                  earliestMorning = MessageEvidence(
                    sessionWxid: wxid,
                    sessionDisplayName: name,
                    localId: m.localId,
                    createTime: ts,
                    isFromMe: true,
                    content: clean,
                  );
                }
                if (dt.hour >= 0 &&
                    dt.hour < 5 &&
                    secOfDay > latestNightSecOfDay) {
                  latestNightSecOfDay = secOfDay;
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

                // 挑选每月代表性我方原话（14~65字、非链接非XML、优先包含标点或完整表达）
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
              // 表达习惯匹配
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

              // 话题匹配（仅匹配 250 字以内纯文本）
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

      if (fValid == 0) continue;

      int peakM = 1;
      int maxMVal = -1;
      for (int i = 0; i < 12; i++) {
        if (fMonthly[i] > maxMVal) {
          maxMVal = fMonthly[i];
          peakM = i + 1;
        }
      }

      allFriends.add(
        FriendMultiDimMetric(
          wxid: wxid,
          displayName: name,
          totalValidMessages: fValid,
          activeDays: dayKeys.length,
          maxStreakDays: _calcMaxStreak(dayKeys),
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
      final monthly = topicMonthly[name]!;
      final total = monthly.fold<int>(0, (a, b) => a + b);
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
        monthlyHits: monthly,
        topFriendWxid: topWxid,
        topFriendName: topWxid == null ? null : wxidToName[topWxid],
      );
    }).toList()
      ..sort((a, b) => b.totalHits.compareTo(a.totalHits));

    // 优先将每月的代表原话绑定到当月最常联系的 Top 1 联系人
    for (int m = 0; m < 12; m++) {
      final counts = monthlyPerFriendCount[m]!;
      if (counts.isEmpty) continue;
      final topWxid = counts.entries
          .reduce((a, b) => a.value >= b.value ? a : b)
          .key;
      final topQuote = monthlyPerFriendQuote[m]![topWxid];
      if (topQuote != null) {
        monthlyQuotes[m] = topQuote;
      }
    }

    // 反查每个联系人的前 4 个高频话题
    final friendTopTopics = <String, List<Map<String, dynamic>>>{};
    for (final f in allFriends) {
      final list = <Map<String, dynamic>>[];
      for (final entry in topicFriend.entries) {
        final cnt = entry.value[f.wxid] ?? 0;
        if (cnt > 0) {
          list.add({'t': entry.key, 'c': cnt});
        }
      }
      list.sort((a, b) => (b['c'] as int).compareTo(a['c'] as int));
      if (list.isNotEmpty) {
        friendTopTopics[f.wxid] = list.take(4).toList();
      }
    }

    return AnnualBlueprintData(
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
      allFriends: allFriends,
      expressionHabits: expressionHabits,
      topics: topics,
      monthlyQuotes: monthlyQuotes,
      friendTopTopics: friendTopTopics,
    );
  }

  static int _calcMaxStreak(Set<int> dayKeys) {
    if (dayKeys.isEmpty) return 0;
    final dates = dayKeys.map((k) {
      return DateTime.utc(k ~/ 10000, (k % 10000) ~/ 100, k % 100);
    }).toList()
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
}
