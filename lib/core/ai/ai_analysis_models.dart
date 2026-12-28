/// 结论性质分类：严格区分事实、统计结果与 AI 推测
enum EvidenceType {
  fact, // 直接来源于聊天原文的明确事实
  stat, // 基于确定性统计口径的量化结果
  inference, // AI 基于多条线索归纳的推测
}

/// 单条带原文溯源锚点的 AI 结论
class AiFinding {
  final String title;
  final String summary;
  final EvidenceType evidenceType;

  /// 对应的聊天消息 ID 列表（用于点击跳转原文）
  final List<int> evidenceMsgIds;

  const AiFinding({
    required this.title,
    required this.summary,
    required this.evidenceType,
    this.evidenceMsgIds = const [],
  });

  factory AiFinding.fromJson(Map<String, dynamic> json) {
    final typeStr = (json['evidence_type'] ?? 'inference').toString();
    final type = switch (typeStr) {
      'fact' => EvidenceType.fact,
      'stat' => EvidenceType.stat,
      _ => EvidenceType.inference,
    };
    final rawIds = json['evidence_msg_ids'];
    final ids = <int>[];
    if (rawIds is List) {
      for (final item in rawIds) {
        final v = item is int ? item : int.tryParse(item.toString());
        if (v != null) ids.add(v);
      }
    }
    return AiFinding(
      title: (json['title'] ?? '').toString(),
      summary: (json['summary'] ?? '').toString(),
      evidenceType: type,
      evidenceMsgIds: ids,
    );
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        'summary': summary,
        'evidence_type': evidenceType.name,
        'evidence_msg_ids': evidenceMsgIds,
      };
}

/// 月度 AI 复盘摘要
class AiMonthlySummary {
  final int year;
  final int month;
  final String overview;
  final List<AiFinding> keyEvents;
  final List<AiFinding> interestsAndGoals;
  final List<AiFinding> moodSignals;

  const AiMonthlySummary({
    required this.year,
    required this.month,
    required this.overview,
    required this.keyEvents,
    required this.interestsAndGoals,
    required this.moodSignals,
  });

  factory AiMonthlySummary.fromJson(
    int year,
    int month,
    Map<String, dynamic> json,
  ) {
    List<AiFinding> parseList(dynamic raw) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AiFinding.fromJson)
          .toList();
    }

    return AiMonthlySummary(
      year: year,
      month: month,
      overview: (json['overview'] ?? '').toString(),
      keyEvents: parseList(json['key_events']),
      interestsAndGoals: parseList(json['interests_and_goals']),
      moodSignals: parseList(json['mood_signals']),
    );
  }
}

/// AI 模型服务配置（同时兼容本地 Ollama/LM Studio 与云端 OpenAI 兼容 API）
class AiProviderConfig {
  /// 例如：
  /// - 本地 Ollama: http://localhost:11434/v1
  /// - OpenAI 兼容 API: https://api.openai.com/v1
  final String baseUrl;
  final String apiKey;
  final String model;
  final double temperature;
  final bool anonymizeBeforeSend;

  const AiProviderConfig({
    required this.baseUrl,
    required this.model,
    this.apiKey = '',
    this.temperature = 0.2,
    this.anonymizeBeforeSend = true,
  });

  bool get isLocal =>
      baseUrl.contains('localhost') || baseUrl.contains('127.0.0.1');
}
