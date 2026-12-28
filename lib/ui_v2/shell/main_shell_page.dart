import 'package:flutter/material.dart';

import '../theme/app_theme_tokens.dart';

enum AppNavSection {
  workbench('年度报告', Icons.auto_stories_outlined, '记忆'),
  dataManagement('数据管理', Icons.storage_outlined, '数据'),
  chatBrowser('聊天记录', Icons.chat_bubble_outline, '数据'),
  chatExport('导出记录', Icons.ios_share_outlined, '数据'),
  settings('设置', Icons.settings_outlined, '系统'),
  guide('使用指南', Icons.help_outline, '系统');

  final String label;
  final IconData icon;
  final String group;
  const AppNavSection(this.label, this.icon, this.group);
}

/// 《今年事今年毕》Codex 风格可折叠分组左侧栏外壳
class MainShellPage extends StatefulWidget {
  final bool isDarkMode;
  final VoidCallback onToggleTheme;
  final AppNavSection? currentSection;
  final ValueChanged<AppNavSection>? onSectionChanged;
  final Widget Function(AppNavSection section)? bodyBuilder;

  const MainShellPage({
    super.key,
    required this.isDarkMode,
    required this.onToggleTheme,
    this.currentSection,
    this.onSectionChanged,
    this.bodyBuilder,
  });

  @override
  State<MainShellPage> createState() => _MainShellPageState();
}

class _MainShellPageState extends State<MainShellPage> {
  AppNavSection _internal = AppNavSection.workbench;
  bool _collapsed = false;

  AppNavSection get _current => widget.currentSection ?? _internal;

  void _select(AppNavSection section) {
    if (widget.onSectionChanged != null) {
      widget.onSectionChanged!(section);
    } else {
      setState(() => _internal = section);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final content = widget.bodyBuilder?.call(_current) ?? const SizedBox();

    return Scaffold(
      backgroundColor: t.surface1,
      body: Row(
        children: [
          AnimatedContainer(
            duration: AppThemeTokens.durationNormal,
            curve: Curves.easeOutCubic,
            width: _collapsed ? 68 : 228,
            decoration: BoxDecoration(
              color: t.surface0,
              border: Border(right: BorderSide(color: t.borderSubtle)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 顶部品牌 + 折叠按钮
                Container(
                  height: 58,
                  padding: EdgeInsets.symmetric(
                    horizontal: _collapsed ? 12 : 16,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: t.accentTerracotta,
                          shape: BoxShape.circle,
                        ),
                      ),
                      if (!_collapsed) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '今年事今年毕',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: t.textPrimary,
                            ),
                          ),
                        ),
                      ],
                      IconButton(
                        tooltip: _collapsed ? '展开侧栏' : '收起侧栏',
                        iconSize: 18,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        onPressed: () =>
                            setState(() => _collapsed = !_collapsed),
                        icon: Icon(
                          _collapsed
                              ? Icons.chevron_right_rounded
                              : Icons.chevron_left_rounded,
                          color: t.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                const SizedBox(height: 8),
                // 分组导航
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    children: _buildGroupedItems(t),
                  ),
                ),
                const Divider(),
                // 底部主题切换
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppThemeTokens.radiusSm),
                    onTap: widget.onToggleTheme,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(AppThemeTokens.radiusSm),
                        border: Border.all(color: t.borderSubtle),
                      ),
                      child: Row(
                        mainAxisAlignment: _collapsed
                            ? MainAxisAlignment.center
                            : MainAxisAlignment.start,
                        children: [
                          Icon(
                            widget.isDarkMode
                                ? Icons.light_mode_outlined
                                : Icons.dark_mode_outlined,
                            size: 16,
                            color: t.textSecondary,
                          ),
                          if (!_collapsed) ...[
                            const SizedBox(width: 8),
                            Text(
                              widget.isDarkMode ? '浅色模式' : '深色模式',
                              style: TextStyle(
                                fontSize: 13,
                                color: t.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: content),
        ],
      ),
    );
  }

  List<Widget> _buildGroupedItems(AppThemeTokens t) {
    final widgets = <Widget>[];
    String? lastGroup;

    for (final section in AppNavSection.values) {
      if (!_collapsed && section.group != lastGroup) {
        if (lastGroup != null) widgets.add(const SizedBox(height: 12));
        widgets.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
            child: Text(
              section.group,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: t.textSecondary.withValues(alpha: 0.7),
              ),
            ),
          ),
        );
        lastGroup = section.group;
      }

      final selected = section == _current;
      widgets.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Tooltip(
            message: _collapsed ? section.label : '',
            child: InkWell(
              borderRadius: BorderRadius.circular(AppThemeTokens.radiusSm),
              onTap: () => _select(section),
              child: Container(
                height: 38,
                padding: EdgeInsets.symmetric(horizontal: _collapsed ? 0 : 10),
                decoration: BoxDecoration(
                  color: selected ? t.surface2 : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppThemeTokens.radiusSm),
                  border: selected ? Border.all(color: t.borderSubtle) : null,
                ),
                child: Row(
                  mainAxisAlignment: _collapsed
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    Icon(
                      section.icon,
                      size: 17,
                      color: selected ? t.accentTerracotta : t.textSecondary,
                    ),
                    if (!_collapsed) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          section.label,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w400,
                            color: selected ? t.textPrimary : t.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return widgets;
  }
}
