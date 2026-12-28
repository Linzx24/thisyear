import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../../models/message.dart';
import '../privacy/privacy_anonymizer.dart';
import 'ai_analysis_models.dart';

/// AI 分析缓存接口（可对接本地 SQLite ai_analysis_cache 表或内存缓存）
abstract class AiCacheStore {
  Future<String?> getCachedJson(String cacheKey);
  Future<void> saveCachedJson({
    required String cacheKey,
    required String scopeType,
    required String scopeId,
    required String modelName,
    required String promptVersion,
    required String inputHash,
    required String resultJson,
  });
}

/// 内存缓存实现（用于快速测试与无数据库场景）
class InMemoryAiCacheStore implements AiCacheStore {
  final Map<String, String> _store = {};

  @override
  Future<String?> getCachedJson(String cacheKey) async => _store[cacheKey];

  @override
  Future<void> saveCachedJson({
    required String cacheKey,
    required String scopeType,
    required String scopeId,
    required String modelName,
    required String promptVersion,
    required String inputHash,
    required String resultJson,
  }) async {
    _store[cacheKey] = resultJson;
  }
}

/// AI 深度分析引擎
///
/// 核心约束：
/// 1. 强制原文溯源：每条输入消息携带 [#localId]，输出必须附带 evidence_msg_ids；
/// 2. 严格区分事实（fact）、统计（stat）与推测（inference）；
/// 3. 不编造事件、不强行煽情、不做医学或心理疾病诊断；
/// 4. 按月/按联系人分批分析并基于输入哈希缓存，避免重复计费。
class AiAnalysisEngine {
  static const String promptVersion = 'v1.0.0';

  final AiProviderConfig config;
  final AiCacheStore cacheStore;
  final PrivacyAnonymizer anonymizer;
  final http.Client _httpClient;

  AiAnalysisEngine({
    required this.config,
    AiCacheStore? cacheStore,
    PrivacyAnonymizer? anonymizer,
    http.Client? httpClient,
  })  : cacheStore = cacheStore ?? InMemoryAiCacheStore(),
        anonymizer = anonymizer ?? PrivacyAnonymizer(),
        _httpClient = httpClient ?? http.Client();

  static const String _systemPrompt = '''
你是一个严谨、克制的个人年度记忆分析助手。
请严格遵守以下规则：
1. 只能基于提供的聊天片段进行分析，严禁编造任何未出现的事件、人物或细节。
2. 每条结论必须标注 evidence_type：
   - "fact"：聊天原文明确提到的事实；
   - "stat"：基于统计数据的客观结论；
   - "inference"：你的合理归纳或推测。
3. 每条结论必须在 evidence_msg_ids 中列出支撑该结论的消息编号（输入中 [#数字] 里的数字）。
4. 语气客观、温和、真诚，不刻意讨好用户，不强行煽情。
5. 严禁进行任何医学或心理疾病诊断。
6. 必须仅输出合法 JSON，不要包含 Markdown 代码块之外的多余解释。
''';

  /// 对单个月份的采样消息执行 AI 复盘（带缓存）
  Future<AiMonthlySummary> analyzeMonth({
    required int year,
    required int month,
    required List<Message> messages,
    int maxSampleMessages = 180,
  }) async {
    final sampled = _sampleRepresentativeMessages(messages, maxSampleMessages);
    final formattedLines = _formatMessagesForPrompt(sampled);
    final inputHash = sha256.convert(utf8.encode(formattedLines)).toString();
    final scopeId = '$year-${month.toString().padLeft(2, '0')}';
    final cacheKey = 'month|$scopeId|${config.model}|$promptVersion|$inputHash';

    final cached = await cacheStore.getCachedJson(cacheKey);
    if (cached != null) {
      return AiMonthlySummary.fromJson(
        year,
        month,
        jsonDecode(cached) as Map<String, dynamic>,
      );
    }

    final userPrompt = '''
以下是用户在 $year 年 $month 月的部分代表性私聊记录（已按时间排序，每行格式为 [#消息ID] [日期] [我/对方] 内容）：

$formattedLines

请输出如下 JSON 结构：
{
  "overview": "100字以内的本月客观总结",
  "key_events": [
    {"title": "事件标题", "summary": "简明描述", "evidence_type": "fact", "evidence_msg_ids": [123]}
  ],
  "interests_and_goals": [
    {"title": "兴趣或目标", "summary": "简明描述", "evidence_type": "inference", "evidence_msg_ids": [456]}
  ],
  "mood_signals": [
    {"title": "情绪表达线索", "summary": "简明描述（不做心理/医学诊断）", "evidence_type": "inference", "evidence_msg_ids": [789]}
  ]
}
''';

    final rawJson = await _callChatCompletion(userPrompt);
    final cleanedJson = _extractJsonObject(rawJson);
    final parsed = jsonDecode(cleanedJson) as Map<String, dynamic>;

    await cacheStore.saveCachedJson(
      cacheKey: cacheKey,
      scopeType: 'month',
      scopeId: scopeId,
      modelName: config.model,
      promptVersion: promptVersion,
      inputHash: inputHash,
      resultJson: cleanedJson,
    );

    return AiMonthlySummary.fromJson(year, month, parsed);
  }

  /// 从大量消息中均匀采样有信息量的文本消息，避免上下文超限
  List<Message> _sampleRepresentativeMessages(
    List<Message> messages,
    int maxCount,
  ) {
    final textMsgs = messages.where((m) {
      if (m.localType != 1) return false;
      final t = m.messageContent.trim();
      return t.length >= 6 && !t.startsWith('<') && !t.startsWith('http');
    }).toList();

    if (textMsgs.length <= maxCount) return textMsgs;

    final step = textMsgs.length / maxCount;
    final result = <Message>[];
    for (int i = 0; i < maxCount; i++) {
      result.add(textMsgs[(i * step).floor()]);
    }
    return result;
  }

  String _formatMessagesForPrompt(List<Message> messages) {
    final buf = StringBuffer();
    for (final m in messages) {
      final dt = m.createTimeDt;
      final dateStr =
          '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      final role = m.isSend == 1 ? '我' : '对方';
      final rawText = m.messageContent.replaceAll('\n', ' ').trim();
      final text = config.anonymizeBeforeSend
          ? anonymizer.sanitizeText(rawText)
          : rawText;
      buf.writeln('[#${m.localId}] [$dateStr] [$role] $text');
    }
    return buf.toString();
  }

  Future<String> _callChatCompletion(String userPrompt) async {
    final base = config.baseUrl.endsWith('/')
        ? config.baseUrl.substring(0, config.baseUrl.length - 1)
        : config.baseUrl;
    final uri = Uri.parse('$base/chat/completions');

    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (config.apiKey.isNotEmpty) 'Authorization': 'Bearer ${config.apiKey}',
    };

    final body = jsonEncode({
      'model': config.model,
      'temperature': config.temperature,
      'messages': [
        {'role': 'system', 'content': _systemPrompt},
        {'role': 'user', 'content': userPrompt},
      ],
    });

    final resp = await _httpClient.post(uri, headers: headers, body: body);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('AI 接口调用失败 (${resp.statusCode}): ${resp.body}');
    }

    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      throw Exception('AI 返回格式异常：缺少 choices');
    }
    return (choices.first['message']['content'] ?? '').toString();
  }

  static String _extractJsonObject(String raw) {
    final trimmed = raw.trim();
    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start >= 0 && end > start) {
      return trimmed.substring(start, end + 1);
    }
    return trimmed;
  }

  void dispose() {
    _httpClient.close();
  }
}
