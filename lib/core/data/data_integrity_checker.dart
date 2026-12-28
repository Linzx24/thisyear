import 'chat_repository.dart';

/// 时间断层记录
class TimeGapIssue {
  final DateTime startDate;
  final DateTime endDate;
  final int missingDays;

  const TimeGapIssue({
    required this.startDate,
    required this.endDate,
    required this.missingDays,
  });
}

/// 数据完整性检查报告
class DataIntegrityReport {
  final int totalSessions;
  final int totalMessages;
  final int duplicateMessageCount;
  final int invalidTimestampCount;
  final int missingAvatarSessionCount;
  final List<TimeGapIssue> timeGaps;

  const DataIntegrityReport({
    required this.totalSessions,
    required this.totalMessages,
    required this.duplicateMessageCount,
    required this.invalidTimestampCount,
    required this.missingAvatarSessionCount,
    required this.timeGaps,
  });

  bool get isHealthy =>
      duplicateMessageCount == 0 &&
      invalidTimestampCount == 0 &&
      timeGaps.isEmpty;
}

/// 数据完整性检查器：识别异常时间断层、重复消息、无效时间戳与缺失头像
class DataIntegrityChecker {
  final ChatRepository repository;

  /// 连续多少天无任何消息视为异常时间断层（默认 5 天）
  final int minGapDays;

  DataIntegrityChecker(this.repository, {this.minGapDays = 5});

  Future<DataIntegrityReport> checkYear(
    int year, {
    void Function(int done, int total)? onProgress,
  }) async {
    final startTs =
        DateTime(year, 1, 1, 0, 0, 0).millisecondsSinceEpoch ~/ 1000;
    final endTs =
        DateTime(year, 12, 31, 23, 59, 59).millisecondsSinceEpoch ~/ 1000;

    final sessions = await repository.getSessions();
    final activeDates = <DateTime>{};

    int totalMessages = 0;
    int duplicateCount = 0;
    int invalidTsCount = 0;
    int missingAvatarCount = 0;

    for (int sIdx = 0; sIdx < sessions.length; sIdx++) {
      final session = sessions[sIdx];
      if (onProgress != null && (sIdx % 10 == 0 || sIdx == sessions.length - 1)) {
        onProgress(sIdx + 1, sessions.length);
      }
      final avatar = await repository.getAvatar(session.username);
      if (avatar == null || !avatar.hasImage) {
        missingAvatarCount++;
      }

      final messages = await repository.getMessages(
        session.username,
        beginTimestamp: startTs,
        endTimestamp: endTs,
        ascending: true,
      );

      final seenKeys = <String>{};
      for (final m in messages) {
        totalMessages++;
        if (m.createTime <= 0) {
          invalidTsCount++;
          continue;
        }

        final dt = DateTime.fromMillisecondsSinceEpoch(m.createTime * 1000);
        activeDates.add(DateTime.utc(dt.year, dt.month, dt.day));

        final dedupKey =
            '${session.username}|${m.createTime}|${m.isSend}|${m.localType}|${m.messageContent.hashCode}';
        if (!seenKeys.add(dedupKey)) {
          duplicateCount++;
        }
      }
    }

    final gaps = _findTimeGaps(activeDates, minGapDays);

    return DataIntegrityReport(
      totalSessions: sessions.length,
      totalMessages: totalMessages,
      duplicateMessageCount: duplicateCount,
      invalidTimestampCount: invalidTsCount,
      missingAvatarSessionCount: missingAvatarCount,
      timeGaps: gaps,
    );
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
}
