import 'dart:io';

import '../analytics/advanced_social_metrics.dart';
import '../analytics/social_analytics_models.dart';
import '../privacy/privacy_anonymizer.dart';

/// AI 复盘专用包导出器（100% 本地离线生成）
///
/// 不直接调用任何外部 AI 接口，不承担模型推理责任；
/// 仅将确定性统计摘要 + 脱敏选项 + 精选提示词打包为 Markdown 文件，
/// 由用户自行决定发送给任意 AI 助手生成个人年度复盘。
class AiPromptPackExporter {
  final PrivacyAnonymizer anonymizer;

  AiPromptPackExporter({PrivacyAnonymizer? anonymizer})
      : anonymizer = anonymizer ?? PrivacyAnonymizer();

  /// 生成 Markdown 格式的 AI 复盘专用包
  String buildMarkdown({
    required SocialAnalyticsReport socialReport,
    required ExtendedSocialReport extendedReport,
    bool anonymize = true,
    int topFriendsCount = 10,
  }) {
    final buf = StringBuffer();
    final year = socialReport.year;

    buf.writeln('# $year 微信个人年度复盘数据包');
    buf.writeln();
    buf.writeln('> 本文件由本地软件离线生成，所有统计数据均为确定性计算结果。');
    buf.writeln('> 你可以直接将本文件发送给任意 AI 助手，生成你的个人年度复盘。');
    buf.writeln();

    buf.writeln('## 一、建议给 AI 的提示词');
    buf.writeln();
    buf.writeln('```text');
    buf.writeln('请仅基于下方提供的 $year 年个人聊天统计数据，帮我写一份真诚、克制的年度复盘：');
    buf.writeln('1. 明确区分“统计事实”与“你的推测”，不要编造未出现的事件；');
    buf.writeln('2. 总结我的年度社交节奏、作息特点与人际关系变化（升温/降温/久别重逢）；');
    buf.writeln('3. 语气客观温和，不强行煽情，不做医学或心理诊断；');
    buf.writeln('4. 最后用 200 字写一段“写给明年自己的话”。');
    buf.writeln('```');
    buf.writeln();

    buf.writeln('## 二、年度核心统计');
    buf.writeln();
    buf.writeln('- 统计年份：$year 年');
    buf.writeln('- 活跃会话数：${socialReport.activeSessions} / ${socialReport.totalSessions}');
    buf.writeln('- 年度总消息数：${socialReport.totalMessages} 条（发送 ${socialReport.totalSent} / 接收 ${socialReport.totalReceived}）');
    buf.writeln('- 全年活跃天数：${socialReport.totalActiveDays} 天');
    buf.writeln('- 深夜消息（00:00–04:59）：${socialReport.lateNightMessages} 条');
    buf.writeln('- 全局主动开启对话比例：${(socialReport.globalMyInitiationRatio * 100).toStringAsFixed(1)}%');
    buf.writeln('- 中位回复时间：${extendedReport.myResponseTime.medianSeconds} 秒（1 分钟内秒回率 ${(extendedReport.myResponseTime.instantReplyRatio * 100).toStringAsFixed(1)}%）');
    if (extendedReport.peakDay != null) {
      final p = extendedReport.peakDay!;
      buf.writeln('- 单日最高聊天量：${p.date.year}-${p.date.month.toString().padLeft(2, '0')}-${p.date.day.toString().padLeft(2, '0')}（${p.totalMessages} 条）');
    }
    buf.writeln('- 久别重逢联系人（静默 ≥60 天后恢复活跃）：${extendedReport.reconnectedFriends.length} 人');
    buf.writeln();

    buf.writeln('## 三、12 个月消息分布');
    buf.writeln();
    for (int i = 0; i < socialReport.monthlyDistribution.length; i++) {
      buf.writeln('- ${i + 1} 月：${socialReport.monthlyDistribution[i]} 条');
    }
    buf.writeln();

    buf.writeln('## 四、常联系 Top $topFriendsCount（${anonymize ? "已匿名化" : "原名"}）');
    buf.writeln();
    final top = socialReport.topFriends(topFriendsCount);
    for (int i = 0; i < top.length; i++) {
      final f = top[i];
      final label = anonymize
          ? anonymizer.registerContact(f.wxid, f.displayName)
          : f.displayName;
      buf.writeln(
        '${i + 1}. **$label**：共 ${f.totalMessages} 条，活跃 ${f.activeDays} 天，最长连续 ${f.maxStreakDays} 天，我方主动率 ${(f.myInitiationRatio * 100).toStringAsFixed(1)}%，趋势：${_trendLabel(f.trendType)}',
      );
    }
    buf.writeln();

    if (extendedReport.myCatchphrases.isNotEmpty) {
      buf.writeln('## 五、年度高频口头禅');
      buf.writeln();
      final phrases = extendedReport.myCatchphrases
          .take(15)
          .map((e) => '${e.phrase}(${e.count}次)')
          .join('、');
      buf.writeln(phrases);
      buf.writeln();
    }

    return buf.toString();
  }

  /// 将 AI 复盘专用包导出到本地文件
  Future<File> exportToFile({
    required String outputPath,
    required SocialAnalyticsReport socialReport,
    required ExtendedSocialReport extendedReport,
    bool anonymize = true,
  }) async {
    final content = buildMarkdown(
      socialReport: socialReport,
      extendedReport: extendedReport,
      anonymize: anonymize,
    );
    final file = File(outputPath);
    await file.parent.create(recursive: true);
    return file.writeAsString(content);
  }

  static String _trendLabel(RelationshipTrendType type) {
    return switch (type) {
      RelationshipTrendType.rising => '越聊越近',
      RelationshipTrendType.cooling => '慢慢变淡',
      RelationshipTrendType.steady => '细水长流',
      RelationshipTrendType.newFriend => '下半年新认识',
      RelationshipTrendType.fadedOut => '下半年较少联系',
    };
  }
}
