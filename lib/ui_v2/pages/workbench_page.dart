import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/analytics/unified_annual_analyzer.dart';
import '../../providers/app_state.dart';
import '../state/memory_app_controller.dart';
import '../theme/app_theme_tokens.dart';

/// 极简 Claude 风格一页式桌面工作台（M4）
///
/// 闭环流程：直连本地数据库或导入只读目录 → 自动体检与计算 → 一键生成个人网页年报 / AI 复盘包
class MemoryWorkbenchPage extends StatefulWidget {
  final MemoryAppController controller;
  final VoidCallback? onOpenDatabaseSetup;
  final VoidCallback? onOpenSettings;

  const MemoryWorkbenchPage({
    super.key,
    required this.controller,
    this.onOpenDatabaseSetup,
    this.onOpenSettings,
  });

  @override
  State<MemoryWorkbenchPage> createState() => _MemoryWorkbenchPageState();
}

class _MemoryWorkbenchPageState extends State<MemoryWorkbenchPage> {
  final _dirController = TextEditingController();
  final _excludeController = TextEditingController();
  final _includeController = TextEditingController();
  bool _anonymize = false;
  bool _includeQuotes = false;
  String? _lastExportPath;

  @override
  void initState() {
    super.initState();
    _dirController.text = widget.controller.dataDirectoryPath;
    widget.controller.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _dirController.dispose();
    _excludeController.dispose();
    _includeController.dispose();
    super.dispose();
  }

  Future<void> _pickDirectory() async {
    final selected = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择聊天记录 JSON 目录（原始文件只读）',
    );
    if (selected != null && selected.isNotEmpty) {
      _dirController.text = selected;
      await widget.controller.loadFromJsonDirectory(selected);
    }
  }

  String _resolveOutputDir() {
    final baseDir = _dirController.text.trim();
    if (baseDir.isNotEmpty) {
      return '${Directory(baseDir).parent.path}\\输出报告';
    }
    return '${Directory.current.path}\\输出报告';
  }

  Future<void> _exportPersonalReport() async {
    final suffix = _anonymize ? '匿名分享版' : '私密版';
    final outPath =
        '${_resolveOutputDir()}\\见字如面_${widget.controller.selectedYear}年度报告_$suffix.html';
    final path = await widget.controller.exportAnnualReportHtml(
      outputPath: outPath,
      anonymize: _anonymize,
      includeQuotes: _includeQuotes,
    );
    setState(() => _lastExportPath = path);
    await launchUrl(Uri.file(path));
  }

  Future<void> _exportAiPack() async {
    final outPath =
        '${_resolveOutputDir()}\\${widget.controller.selectedYear}_AI复盘专用包.md';
    final path = await widget.controller.exportAiPromptPack(
      outputPath: outPath,
      anonymize: true,
    );
    setState(() => _lastExportPath = path);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final ctrl = widget.controller;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppThemeTokens.space2xl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('今年事今年毕 · 个人记忆工作台',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              Text(
                '本地只读分析，一键生成独立离线网页版个人年度报告与 AI 复盘包。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              // 新手四步流程引导条
              Builder(
                builder: (context) {
                  final dbConnected =
                      context.watch<AppState>().databaseService.isConnected;
                  final hasAnalyzed = ctrl.hasData;
                  final hasExported = _lastExportPath != null;
                  final currentStep = hasExported
                      ? 4
                      : (hasAnalyzed ? 3 : (dbConnected ? 2 : 1));
                  Widget stepChip(int idx, String label, VoidCallback? onTap) {
                    final done = currentStep > idx;
                    final active = currentStep == idx;
                    return InkWell(
                      onTap: onTap,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: active
                              ? t.accentTerracotta.withValues(alpha: 0.14)
                              : (done
                                  ? t.surface2
                                  : Colors.transparent),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: active
                                ? t.accentTerracotta
                                : t.borderSubtle,
                          ),
                        ),
                        child: Text(
                          '${done ? "✓" : "$idx."} $label',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                            color: active
                                ? t.accentTerracotta
                                : t.textSecondary,
                          ),
                        ),
                      ),
                    );
                  }

                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      stepChip(1, '配置目录', widget.onOpenSettings),
                      Text('→', style: TextStyle(color: t.textSecondary, fontSize: 12)),
                      stepChip(2, '数据管理', widget.onOpenDatabaseSetup),
                      Text('→', style: TextStyle(color: t.textSecondary, fontSize: 12)),
                      stepChip(3, '读取分析', null),
                      Text('→', style: TextStyle(color: t.textSecondary, fontSize: 12)),
                      stepChip(4, '生成报告', null),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),

              // 1. 数据接入卡（支持直连本地库或导入只读 JSON 文件夹）
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('1. 接入聊天数据',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 12),
                      // 会话范围选择（私聊/群聊/全部）
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('统计范围：', style: Theme.of(context).textTheme.bodySmall),
                          ...SessionScopeMode.values.map((m) {
                            final selected = ctrl.scopeMode == m;
                            return ChoiceChip(
                              label: Text(m.label),
                              selected: selected,
                              onSelected: ctrl.isLoading
                                  ? null
                                  : (_) => ctrl.setScopeMode(m),
                            );
                          }),
                          const SizedBox(width: 8),
                          Text('年份：', style: Theme.of(context).textTheme.bodySmall),
                          DropdownButton<int>(
                            value: ctrl.selectedYear,
                            underline: const SizedBox(),
                            items: List.generate(
                              8,
                              (i) => DateTime.now().year - i,
                            ).map((y) {
                              return DropdownMenuItem(
                                value: y,
                                child: Text('$y 年'),
                              );
                            }).toList(),
                            onChanged: ctrl.isLoading
                                ? null
                                : (y) {
                                    if (y != null) ctrl.setSelectedYear(y);
                                  },
                          ),
                          OutlinedButton.icon(
                            onPressed: ctrl.isLoading
                                ? null
                                : () async {
                                    final picked = await showDateRangePicker(
                                      context: context,
                                      firstDate: DateTime(2015, 1, 1),
                                      lastDate: DateTime(2030, 12, 31),
                                      initialDateRange: (ctrl.customStartDate !=
                                                  null &&
                                              ctrl.customEndDate != null)
                                          ? DateTimeRange(
                                              start: ctrl.customStartDate!,
                                              end: ctrl.customEndDate!,
                                            )
                                          : DateTimeRange(
                                              start: DateTime(
                                                  ctrl.selectedYear, 1, 1),
                                              end: DateTime(
                                                  ctrl.selectedYear, 12, 31),
                                            ),
                                    );
                                    if (picked != null) {
                                      ctrl.setCustomDateRange(
                                        picked.start,
                                        picked.end,
                                      );
                                    }
                                  },
                            icon: const Icon(Icons.date_range_outlined, size: 16),
                            label: Text(
                              (ctrl.customStartDate != null &&
                                      ctrl.customEndDate != null)
                                  ? '${ctrl.customStartDate!.month}.${ctrl.customStartDate!.day}–${ctrl.customEndDate!.month}.${ctrl.customEndDate!.day}'
                                  : '自定义日期',
                            ),
                          ),
                          if (ctrl.customStartDate != null)
                            IconButton(
                              tooltip: '恢复整年',
                              icon: const Icon(Icons.close, size: 16),
                              onPressed: ctrl.isLoading
                                  ? null
                                  : () => ctrl.setCustomDateRange(null, null),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _excludeController,
                              onChanged: (v) =>
                                  ctrl.setFilterKeywords(excludeText: v),
                              decoration: const InputDecoration(
                                hintText: '排除群/联系人关键词（逗号分隔，可选）',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _includeController,
                              onChanged: (v) =>
                                  ctrl.setFilterKeywords(includeText: v),
                              decoration: const InputDecoration(
                                hintText: '额外包含群名关键词（逗号分隔，可选）',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          ElevatedButton.icon(
                            onPressed: ctrl.isLoading
                                ? null
                                : () {
                                    final appState = context.read<AppState>();
                                    ctrl.loadFromEchoTraceDatabase(
                                      appState.databaseService,
                                    );
                                  },
                            icon: const Icon(Icons.storage_outlined, size: 18),
                            label: const Text('直接读取已连接数据库'),
                          ),
                          if (widget.onOpenDatabaseSetup != null)
                            OutlinedButton.icon(
                              onPressed: widget.onOpenDatabaseSetup,
                              icon: const Icon(Icons.storage_rounded, size: 18),
                              label: const Text('数据管理'),
                            ),
                          if (widget.onOpenSettings != null)
                            OutlinedButton.icon(
                              onPressed: widget.onOpenSettings,
                              icon: const Icon(Icons.settings_outlined, size: 18),
                              label: const Text('首次使用：前往设置配置目录'),
                            ),
                        ],
                      ),
                      const Divider(height: 28),
                      Text(
                        '或导入已导出的 JSON 文件夹（原始文件只读）：',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _dirController,
                              decoration: const InputDecoration(
                                hintText: '选择或输入已导出的 JSON 文件夹路径',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton(
                            onPressed: ctrl.isLoading ? null : _pickDirectory,
                            child: const Text('选择文件夹'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: ctrl.isLoading
                                ? null
                                : () => ctrl
                                    .loadFromJsonDirectory(_dirController.text),
                            child: Text(ctrl.isLoading ? '分析中...' : '加载目录'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (ctrl.isLoading) ...[
                        Row(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: ctrl.progress,
                                  minHeight: 7,
                                  backgroundColor: t.borderSubtle,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    t.accentTerracotta,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              '${((ctrl.progress ?? 0) * 100).round()}%',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: t.accentTerracotta,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                      Text(
                        ctrl.errorMessage ?? ctrl.statusMessage,
                        style: TextStyle(
                          fontSize: 13,
                          color: ctrl.errorMessage != null
                              ? Theme.of(context).colorScheme.error
                              : t.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // 2. 一键生成区
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('2. 一键生成离线报告',
                              style: Theme.of(context).textTheme.titleMedium),
                          Row(
                            children: [
                              Switch(
                                value: _includeQuotes,
                                onChanged: (v) =>
                                    setState(() => _includeQuotes = v),
                              ),
                              const Text('展示聊天切片'),
                              const SizedBox(width: 14),
                              Switch(
                                value: _anonymize,
                                onChanged: (v) => setState(() => _anonymize = v),
                              ),
                              const Text('匿名分享版'),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          ElevatedButton.icon(
                            onPressed: ctrl.hasData ? _exportPersonalReport : null,
                            icon: const Icon(Icons.auto_stories_outlined, size: 18),
                            label: const Text('生成个人年度报告（网页）'),
                          ),
                          OutlinedButton.icon(
                            onPressed: ctrl.hasData ? _exportAiPack : null,
                            icon: const Icon(Icons.ios_share_outlined, size: 18),
                            label: const Text('导出 AI 复盘专用包（MD）'),
                          ),
                        ],
                      ),
                      if (_lastExportPath != null) ...[
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '最近导出：$_lastExportPath',
                                style: Theme.of(context).textTheme.bodySmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            TextButton.icon(
                              onPressed: () => launchUrl(Uri.file(_lastExportPath!)),
                              icon: const Icon(Icons.open_in_new, size: 15),
                              label: const Text('打开文件'),
                            ),
                            TextButton.icon(
                              onPressed: () => Process.run(
                                'explorer.exe',
                                ['/select,', _lastExportPath!],
                              ),
                              icon: const Icon(Icons.folder_open, size: 15),
                              label: const Text('定位文件夹'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
