/// 本地隐私脱敏与匿名化工具
///
/// 用途：
/// 1. 在将聊天片段发送给云端 AI 模型前，脱敏人名、微信号与常见敏感信息；
/// 2. 生成“匿名分享版”年度报告时，将联系人统一替换为稳定代号。
class PrivacyAnonymizer {
  final Map<String, String> _wxidToAlias = {};
  final Map<String, String> _nameToAlias = {};
  int _counter = 0;

  static final RegExp _phoneRegex = RegExp(r'(?<!\d)1[3-9]\d{9}(?!\d)');
  static final RegExp _idCardRegex = RegExp(r'(?<!\d)\d{17}[\dXx](?!\d)');
  static final RegExp _emailRegex =
      RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');
  static final RegExp _wxidRegex = RegExp(r'\bwxid_[A-Za-z0-9_-]+\b');

  /// 注册联系人并返回稳定匿名代号（例如：联系人01）
  String registerContact(String wxid, String displayName) {
    final existing = _wxidToAlias[wxid];
    if (existing != null) return existing;

    _counter++;
    final alias = '联系人${_counter.toString().padLeft(2, '0')}';
    _wxidToAlias[wxid] = alias;
    if (displayName.trim().isNotEmpty) {
      _nameToAlias[displayName.trim()] = alias;
    }
    return alias;
  }

  /// 获取已注册的匿名代号
  String aliasForWxid(String wxid) =>
      _wxidToAlias[wxid] ?? registerContact(wxid, '');

  /// 对单条聊天文本执行敏感信息脱敏
  String sanitizeText(String text, {bool maskRegisteredNames = true}) {
    var result = text
        .replaceAll(_phoneRegex, '[手机号]')
        .replaceAll(_idCardRegex, '[证件号]')
        .replaceAll(_emailRegex, '[邮箱]')
        .replaceAll(_wxidRegex, '[微信号]');

    if (maskRegisteredNames && _nameToAlias.isNotEmpty) {
      // 按名称长度降序替换，避免短名误伤长名
      final entries = _nameToAlias.entries.toList()
        ..sort((a, b) => b.key.length.compareTo(a.key.length));
      for (final entry in entries) {
        if (entry.key.length >= 2) {
          result = result.replaceAll(entry.key, entry.value);
        }
      }
    }
    return result;
  }
}
