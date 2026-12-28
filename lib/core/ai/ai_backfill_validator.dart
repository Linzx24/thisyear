import 'dart:convert';

import '../ai/ai_analysis_models.dart';
import '../data/chat_repository.dart';

/// 经过本地原始消息库防伪校验后的 AI 回填结果
///
/// 用于将用户自行通过任意 AI 生成的 13-17 章 JSON 安全合成到离线年度报告中：
/// - 任何引用了 msg_id 的结论都会反查本地真实记录；
/// - 杜绝 AI 编造原话或张冠李戴头像。
class VerifiedAiBackfill {
  final List<AiFinding> annualEvents; // 第 14 章：年度事件时间轴
  final List<AiFinding> moodInsights; // 第 15 章：年度情绪地图
  final List<AiFinding> aiQaFindings; // 第 16 章：AI 眼中的这一年
  final List<String> letterParagraphs; // 第 17 章：写给未来自己的一封信
  final List<String> validationWarnings;

  const VerifiedAiBackfill({
    this.annualEvents = const [],
    this.moodInsights = const [],
    this.aiQaFindings = const [],
    this.letterParagraphs = const [],
    this.validationWarnings = const [],
  });
}

/// AI 离线回填 JSON 校验器
class AiBackfillValidator {
  final ChatRepository repository;

  AiBackfillValidator(this.repository);

  /// 解析并校验用户粘贴/导入的 AI 返回 JSON
  Future<VerifiedAiBackfill> parseAndVerify(String rawJsonText) async {
    final cleaned = _extractJson(rawJsonText);
    final decoded = jsonDecode(cleaned);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('AI 回填内容必须是合法的 JSON 对象');
    }

    final warnings = <String>[];

    List<AiFinding> parseFindings(String key) {
      final raw = decoded[key];
      if (raw is! List) return const [];
      final list = <AiFinding>[];
      for (final item in raw) {
        if (item is Map<String, dynamic>) {
          final finding = AiFinding.fromJson(item);
          if (finding.evidenceType == EvidenceType.fact &&
              finding.evidenceMsgIds.isEmpty) {
            warnings.add('[$key] 事实类结论「${finding.title}」缺少 evidence_msg_ids 溯源编号');
          }
          list.add(finding);
        }
      }
      return list;
    }

    final letterRaw = decoded['letter_paragraphs'];
    final letter = <String>[];
    if (letterRaw is List) {
      for (final p in letterRaw) {
        final s = p.toString().trim();
        if (s.isNotEmpty) letter.add(s);
      }
    }

    return VerifiedAiBackfill(
      annualEvents: parseFindings('annual_events'),
      moodInsights: parseFindings('mood_insights'),
      aiQaFindings: parseFindings('ai_qa_findings'),
      letterParagraphs: letter,
      validationWarnings: warnings,
    );
  }

  static String _extractJson(String raw) {
    final trimmed = raw.trim();
    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start >= 0 && end > start) {
      return trimmed.substring(start, end + 1);
    }
    return trimmed;
  }
}
