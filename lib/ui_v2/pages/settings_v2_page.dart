import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/app_state.dart';
import '../../services/config_service.dart';
import '../theme/app_theme_tokens.dart';

/// 《今年事今年毕》极简 Claude 风格设置页
///
/// 仅保留普通用户真正需要的本地数据目录配置，彻底移除多余调试项与旧版文案。
class SettingsV2Page extends StatefulWidget {
  const SettingsV2Page({super.key});

  @override
  State<SettingsV2Page> createState() => _SettingsV2PageState();
}

class _SettingsV2PageState extends State<SettingsV2Page> {
  final _configService = ConfigService();
  final _dbPathController = TextEditingController();
  final _keyController = TextEditingController();
  bool _obscureKey = true;
  bool _isSaving = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    final dbPath = await _configService.getDatabasePath();
    final key = await _configService.getDecryptKey();
    if (!mounted) return;
    setState(() {
      _dbPathController.text = dbPath ?? '';
      _keyController.text = key ?? '';
    });
  }

  Future<void> _pickDatabaseDir() async {
    final selected = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择本地聊天数据根目录',
    );
    if (selected != null && selected.isNotEmpty) {
      setState(() {
        _dbPathController.text = selected;
        _statusMessage = '已选择目录，请点击“保存配置”生效';
      });
    }
  }

  Future<void> _autoDetectDir() async {
    final userProfile = Platform.environment['USERPROFILE'] ?? '';
    final candidates = [
      '$userProfile\\Documents\\xwechat_files',
      '$userProfile\\Documents\\WeChat Files',
    ];
    for (final path in candidates) {
      if (await Directory(path).exists()) {
        setState(() {
          _dbPathController.text = path;
          _statusMessage = '已自动检测到本地目录：$path';
        });
        return;
      }
    }
    setState(() {
      _statusMessage = '未在默认文档目录找到本地数据，请点击“手动选择”';
    });
  }

  Future<void> _saveConfig() async {
    final path = _dbPathController.text.trim();
    if (path.isEmpty) {
      setState(() => _statusMessage = '请先选择或输入有效的数据目录');
      return;
    }
    setState(() {
      _isSaving = true;
      _statusMessage = '正在保存配置...';
    });
    try {
      await _configService.saveDatabasePath(path);
      final key = _keyController.text.trim();
      if (key.isNotEmpty) {
        await _configService.saveDecryptKey(key);
      }
      if (mounted) {
        await context.read<AppState>().initialize();
        setState(() => _statusMessage = '配置已保存');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _statusMessage = '保存失败：$e');
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  void dispose() {
    _dbPathController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppThemeTokens.space2xl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('设置', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              Text(
                '配置本地数据目录。所有数据仅在本机只读处理，绝不上传任何服务器。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 24),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('本地数据根目录',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 6),
                      Text(
                        '用于自动发现本地聊天数据库（若仅使用导出 JSON 文件夹，可忽略此项）。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _dbPathController,
                        decoration: const InputDecoration(
                          hintText: '点击“自动检测”或“手动选择”本地数据目录',
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text('数据库密钥（手动输入）',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 6),
                      Text(
                        '如需读取本地加密数据库，请手动输入 64 位十六进制密钥（仅保存在本机）。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _keyController,
                        obscureText: _obscureKey,
                        decoration: InputDecoration(
                          hintText: '64 位十六进制密钥（可选）',
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscureKey = !_obscureKey),
                            icon: Icon(
                              _obscureKey
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 18,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _isSaving ? null : _autoDetectDir,
                            icon: const Icon(Icons.search, size: 17),
                            label: const Text('自动检测'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _isSaving ? null : _pickDatabaseDir,
                            icon: const Icon(Icons.folder_open_outlined, size: 17),
                            label: const Text('手动选择'),
                          ),
                          ElevatedButton(
                            onPressed: _isSaving ? null : _saveConfig,
                            child: Text(_isSaving ? '保存中...' : '保存配置'),
                          ),
                        ],
                      ),
                      if (_statusMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _statusMessage!,
                          style: TextStyle(fontSize: 13, color: t.textSecondary),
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
