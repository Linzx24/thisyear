// 应用入口：处理 CLI 导出参数，启动《今年事今年毕》统一 Claude 风格桌面客户端
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'cli/cli_export_runner.dart';
import 'pages/chat_export_page.dart';
import 'pages/chat_page.dart';
import 'pages/data_management_page.dart';
import 'pages/settings_page.dart';
import 'providers/app_state.dart';
import 'services/config_service.dart';
import 'ui_v2/pages/workbench_page.dart';
import 'ui_v2/shell/main_shell_page.dart';
import 'ui_v2/state/memory_app_controller.dart';
import 'ui_v2/theme/claude_theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    unawaited(ConfigService().markLaunchCrashed());
  };

  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    unawaited(ConfigService().markLaunchCrashed());
    return false;
  };

  final cliRunner = CliExportRunner();
  final cliExitCode = await cliRunner.tryHandle(args);
  if (cliExitCode != null) {
    exit(cliExitCode);
  }

  runApp(const ThisYearApp());
}

class ThisYearApp extends StatefulWidget {
  const ThisYearApp({super.key});

  @override
  State<ThisYearApp> createState() => _ThisYearAppState();
}

class _ThisYearAppState extends State<ThisYearApp> {
  final MemoryAppController _memoryController = MemoryAppController();
  bool _isDarkMode = false;
  AppNavSection _currentSection = AppNavSection.workbench;

  @override
  void dispose() {
    _memoryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) {
        final appState = AppState();
        appState.initialize();
        return appState;
      },
      child: MaterialApp(
        title: '今年事今年毕 - 微信个人年度报告与记忆系统',
        debugShowCheckedModeBanner: false,
        theme: ClaudeTheme.light(),
        darkTheme: ClaudeTheme.dark(),
        themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
        home: MainShellPage(
          isDarkMode: _isDarkMode,
          currentSection: _currentSection,
          onSectionChanged: (s) => setState(() => _currentSection = s),
          onToggleTheme: () => setState(() => _isDarkMode = !_isDarkMode),
          bodyBuilder: (section) {
            switch (section) {
              case AppNavSection.workbench:
                return MemoryWorkbenchPage(
                  controller: _memoryController,
                  onOpenDatabaseSetup: () => setState(
                    () => _currentSection = AppNavSection.dataManagement,
                  ),
                  onOpenSettings: () => setState(
                    () => _currentSection = AppNavSection.settings,
                  ),
                );
              case AppNavSection.dataManagement:
                return const DataManagementPage();
              case AppNavSection.chatBrowser:
                return const ChatPage();
              case AppNavSection.chatExport:
                return const ChatExportPage();
              case AppNavSection.settings:
                return const SettingsPage();
              case AppNavSection.guide:
                return const _QuickGuidePage();
            }
          },
        ),
      ),
    );
  }
}

class _QuickGuidePage extends StatelessWidget {
  const _QuickGuidePage();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget step(String num, String title, String desc) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                child: Text(num, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Text(desc, style: textTheme.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('快速上手指南', style: textTheme.headlineSmall),
              const SizedBox(height: 6),
              Text('只需三步，在本地离线生成你的个人年度报告。所有数据均只读处理，绝不上传任何服务器。',
                  style: textTheme.bodyMedium),
              const SizedBox(height: 24),
              step('1', '配置本地数据目录',
                  '前往左侧「设置」，配置本地聊天数据目录并保存；如果你已有导出的 JSON 聊天文件夹，可直接跳过此步。'),
              const SizedBox(height: 12),
              step('2', '加载数据并体检',
                  '在左侧「年度报告」页点击“直接读取已连接数据库”，或选择已导出的 JSON 文件夹，软件会自动完成完整性体检与全年指标计算。'),
              const SizedBox(height: 12),
              step('3', '一键生成离线报告与 AI 复盘包',
                  '点击“生成个人年度报告（网页）”即可在浏览器沉浸式阅读、切换 4 套主题或打印为 PDF；勾选“匿名分享版”可彻底移除真实姓名与头像。你也可以导出脱敏 Markdown 复盘包发送给任意 AI 生成深度个人复盘。'),
            ],
          ),
        ),
      ),
    );
  }
}
