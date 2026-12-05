import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../network/downloader.dart';
import '../platform/platform_paths.dart';
import '../storage/app_config.dart';
import 'loader_installer.dart';
import 'version_config.dart';
import 'version_files.dart';
import 'version_installer.dart';
import 'version_manifest.dart';

/// 给主页下拉 / 版本卡片使用的已安装版本信息。
class InstalledVersion {
  const InstalledVersion({
    required this.id,
    required this.name,
    required this.icon,
    required this.category,
    required this.favorite,
  });

  final String id;
  final String name;
  final String icon;
  final String category;
  final bool favorite;
}

/// 逐行翻译 backend/version_manager.py（Qt 信号改为 ChangeNotifier）：
/// 版本清单拉取、分类 Tab、安装调度（核心 → 资源两阶段）、扫描/删除已安装版本、
/// 版本专属配置与收藏。
///
/// 所有网络请求都是 Dart 异步 Task，不阻塞 UI。
class VersionManager extends ChangeNotifier {
  VersionManager({Directory? gameDir})
      : _mcDir = gameDir ?? _defaultGameDir(),
        _selectedVersion = AppConfig.instance.lastVersion {
    _rescanInstalled();
  }

  /// 默认游戏目录：用户在设置里指定过就用它，否则回退系统默认。
  static Directory _defaultGameDir() {
    final String saved = AppConfig.instance.gameDirPath;
    if (saved.isNotEmpty) return Directory(saved);
    return PlatformPaths.minecraftDir;
  }

  Directory _mcDir;

  List<VersionEntry> _entries = <VersionEntry>[];
  String _category = 'release';
  bool _loading = false;
  String _error = '';
  List<String> _installed = <String>[];
  String _installing = '';
  int _progressDone = 0;
  int _progressTotal = 0;
  String _phase = '';
  String _stageText = '';
  String? _selectedVersion;
  bool _disposed = false;

  /// 已安装版本信息缓存：安装进度高频通知时避免反复读配置文件。
  List<InstalledVersion>? _installedInfoCache;

  // ── 只读状态 ─────────────────────────────
  Directory get gameDir => _mcDir;

  /// 当前分类 Tab 下的版本 id 列表（保持 manifest 顺序）。
  List<String> get versions =>
      VersionManifest.idsForCategory(_entries, _category);

  /// 完整版本清单（下载页需要取选中版本的 JSON 地址）。
  List<VersionEntry> get entries => List<VersionEntry>.unmodifiable(_entries);

  String get category => _category;
  bool get loading => _loading;
  String get error => _error;
  List<String> get installedVersions => List<String>.unmodifiable(_installed);
  String get installing => _installing;
  int get progressDone => _progressDone;
  int get progressTotal => _progressTotal;

  /// 下载页使用的自由阶段文案（安装原版 / 下载加载器 / 运行安装器…）。
  String get installStageText => _stageText;

  /// 当前安装阶段：核心文件 / 资源文件 / 空（空闲）。
  String get installingPhase {
    if (_phase == 'core') return '核心文件';
    if (_phase == 'assets') return '资源文件';
    return '';
  }

  /// 当前选中的版本：上次保存的优先，失效则回退到第一个已安装版本。
  String? get selectedVersionId {
    if (_installed.isEmpty) return null;
    final String? selected = _selectedVersion;
    if (selected != null && _installed.contains(selected)) return selected;
    return _installed.first;
  }

  /// 给 UI 的版本卡片数据：id / 显示名 / 图标 / 分类 / 收藏。
  List<InstalledVersion> get installedInfo =>
      _installedInfoCache ??= _buildInstalledInfo();

  /// 某个已安装版本对应的底层 Minecraft 版本号：
  /// 加载器版本（Fabric/Forge 等）的目录名不是纯版本号，需读 json 的 inheritsFrom。
  String baseGameVersion(String versionId) {
    final Map<String, dynamic>? json = VersionFiles.readJson(_mcDir, versionId);
    final Object? parent = json?['inheritsFrom'];
    if (parent is String && parent.isNotEmpty) return parent;
    return versionId;
  }

  List<InstalledVersion> _buildInstalledInfo() {
    final List<String> favorites = AppConfig.instance.favorites();
    final List<InstalledVersion> entries = <InstalledVersion>[];
    for (final String id in _installed) {
      final Map<String, dynamic> cfg = VersionConfig.load(_mcDir, id);
      final Object? name = cfg['name'];
      final Object? icon = cfg['icon'];
      final Object? category = cfg['category'];
      entries.add(
        InstalledVersion(
          id: id,
          name: name is String && name.isNotEmpty ? name : id,
          icon: icon is String ? icon : '',
          category: category is String && category.isNotEmpty ? category : '原版',
          favorite: favorites.contains(id),
        ),
      );
    }
    return entries;
  }

  // ── 清单拉取 / 分类 ──────────────────────
  Future<void> fetchVersions() async {
    if (_loading) return;
    _loading = true;
    _error = '';
    _notify();

    final Downloader downloader = Downloader();
    try {
      _entries = await VersionManifest.fetch(downloader);
      _loading = false;
      _notify();
    } catch (error) {
      _error = _errorText(error);
      _loading = false;
      _notify();
    } finally {
      downloader.close();
    }
  }

  /// 切换版本列表分类：release=正式版 / snapshot=快照版 / old=远古版。
  void setCategory(String category) {
    if (!VersionManifest.typeGroups.containsKey(category)) return;
    if (category == _category) return;
    _category = category;
    _notify();
  }

  void selectVersion(String versionId) {
    if (_selectedVersion == versionId) return;
    _selectedVersion = versionId;
    AppConfig.instance.saveLastVersion(versionId);
    _notify();
  }

  // ── 安装 ─────────────────────────────────
  Future<void> installVersion(String versionId) async {
    if (_installing.isNotEmpty || versionId.isEmpty) return;

    String? url;
    for (final VersionEntry entry in _entries) {
      if (entry.id == versionId) {
        url = entry.url;
        break;
      }
    }
    if (url == null || url.isEmpty) {
      _error = '找不到版本 JSON 地址';
      _notify();
      return;
    }

    _installing = versionId;
    _progressDone = 0;
    _progressTotal = 0;
    _phase = 'core';
    _error = '';
    _notify();

    final Downloader downloader = Downloader();
    try {
      final VersionInstaller installer = VersionInstaller(
        mcDir: _mcDir,
        downloader: downloader,
      );
      await installer.install(
        versionId,
        url,
        onProgress: (int done, int total) {
          _progressDone = done;
          _progressTotal = total;
          _notify();
        },
        onPhase: (String phase) {
          _phase = phase;
          _progressDone = 0;
          _progressTotal = 0;
          _notify();
        },
      );
      _rescanInstalled();
    } catch (error) {
      _error = '安装失败：${_errorText(error)}';
    } finally {
      downloader.close();
      _installing = '';
      _phase = '';
      _notify();
    }
  }

  // ── 下载中心：配置后安装 ─────────────────
  /// 原版底座 → 加载器 → Fabric API / OptiFine。
  /// 成功返回新版本 id 并自动选中；失败返回 null，错误写入 error。
  Future<String?> installConfigured(InstallPlan plan) async {
    if (_installing.isNotEmpty) return null;
    if (plan.mcVersionJsonUrl.isEmpty) {
      _error = '找不到 Minecraft ${plan.mcVersion} 的版本 JSON 地址';
      _notify();
      return null;
    }

    _installing =
        plan.versionName.isNotEmpty ? plan.versionName : plan.mcVersion;
    _progressDone = 0;
    _progressTotal = 0;
    _stageText = '准备安装…';
    _phase = '';
    _error = '';
    _notify();

    final Downloader downloader = Downloader();
    try {
      final LoaderInstaller installer = LoaderInstaller(
        mcDir: _mcDir,
        downloader: downloader,
      );
      final String newId = await installer.install(
        plan,
        onProgress: (String stage, int done, int total) {
          _stageText = stage;
          _progressDone = done;
          _progressTotal = total;
          _notify();
        },
      );
      _rescanInstalled();
      _selectedVersion = newId;
      AppConfig.instance.saveLastVersion(newId);
      _installedInfoCache = null;
      return newId;
    } catch (error) {
      _error = '安装失败：${_errorText(error)}';
      return null;
    } finally {
      downloader.close();
      _installing = '';
      _stageText = '';
      _progressDone = 0;
      _progressTotal = 0;
      _notify();
    }
  }

  // ── 删除 ─────────────────────────────────
  Future<void> deleteVersion(String versionId) async {
    if (versionId.isEmpty) return;
    if (_installing.isNotEmpty) {
      _error = '正在安装版本，稍后再删除';
      _notify();
      return;
    }
    // 只接受 versions 下的直接子目录名，禁止路径穿越
    if (versionId.contains('/') ||
        versionId.contains('\\') ||
        versionId.contains('..') ||
        versionId.contains(':')) {
      _error = '非法版本名，无法删除';
      _notify();
      return;
    }

    final Directory root = Directory('${_mcDir.path}/versions');
    final Directory target = Directory('${root.path}/$versionId');
    if (!target.existsSync() ||
        target.parent.absolute.path != root.absolute.path) {
      _error = '未找到该版本目录';
      _notify();
      return;
    }

    try {
      await target.delete(recursive: true);
    } catch (error) {
      _error = '删除失败（游戏可能仍在运行）：${_errorText(error)}';
      _notify();
      return;
    }

    if (_selectedVersion == versionId) {
      _selectedVersion = '';
      AppConfig.instance.saveLastVersion('');
    }
    final List<String> favorites = AppConfig.instance.favorites();
    if (favorites.remove(versionId)) {
      AppConfig.instance.saveFavorites(favorites);
    }
    _rescanInstalled();
    _notify();
  }

  void refreshInstalled() {
    _rescanInstalled();
  }

  /// 切换游戏根目录：即时重扫已安装版本，并持久化（重启后仍生效）。
  void setGameDir(Directory dir) {
    if (dir.path == _mcDir.path) return;
    _mcDir = dir;
    AppConfig.instance.saveGameDir(dir.path);
    _installedInfoCache = null;
    _selectedVersion = '';
    AppConfig.instance.saveLastVersion('');
    _rescanInstalled();
    _notify();
  }

  /// 某个版本的目录路径（打开版本文件夹用）。
  Directory versionDir(String versionId) => Directory(
        '${_mcDir.path}${Platform.pathSeparator}versions'
        '${Platform.pathSeparator}$versionId',
      );

  // ── 复制版本（PCL2 风格：整个目录克隆） ────
  /// 把 versions/[fromId] 复制为 versions/[newId]，并重命名 json/jar、
  /// 改写 json 的 id 字段使新版本可被识别。成功后自动重扫并选中。
  Future<void> duplicateVersion(String fromId, String newId) async {
    if (fromId.isEmpty || newId.isEmpty) {
      _error = '版本名不能为空';
      _notify();
      return;
    }
    if (!_installed.contains(fromId)) {
      _error = '源版本不存在';
      _notify();
      return;
    }
    if (_invalidName(newId)) {
      _error = '新版本名包含非法字符';
      _notify();
      return;
    }
    final Directory src = versionDir(fromId);
    final Directory dst = versionDir(newId);
    if (dst.existsSync()) {
      _error = '已存在同名版本：$newId';
      _notify();
      return;
    }
    try {
      _copyDirectory(src, dst);
      // 重命名 json / jar 使文件名匹配 newId
      final File jsonFile =
          File('${dst.path}${Platform.pathSeparator}$fromId.json');
      if (jsonFile.existsSync()) {
        final File newJson =
            File('${dst.path}${Platform.pathSeparator}$newId.json');
        await jsonFile.rename(newJson.path);
        // 改写 json 内的 id 字段
        try {
          final Object? decoded = jsonDecode(newJson.readAsStringSync());
          if (decoded is Map) {
            decoded['id'] = newId;
            newJson.writeAsStringSync(
              const JsonEncoder.withIndent('  ').convert(decoded),
            );
          }
        } catch (_) {
          // json 损坏不阻断复制，仅不改 id
        }
      }
      final File jarFile =
          File('${dst.path}${Platform.pathSeparator}$fromId.jar');
      if (jarFile.existsSync()) {
        await jarFile.rename(
          '${dst.path}${Platform.pathSeparator}$newId.jar',
        );
      }
    } catch (error) {
      _error = '复制失败：${_errorText(error)}';
      // 清理半成品
      try {
        if (dst.existsSync()) await dst.delete(recursive: true);
      } catch (_) {}
      _notify();
      return;
    }
    _rescanInstalled();
    _selectedVersion = newId;
    AppConfig.instance.saveLastVersion(newId);
    _installedInfoCache = null;
    _notify();
  }

  bool _invalidName(String name) =>
      name.contains('/') ||
      name.contains('\\') ||
      name.contains('..') ||
      name.contains(':');

  void _copyDirectory(Directory src, Directory dst) {
    dst.createSync(recursive: true);
    for (final FileSystemEntity entity in src.listSync()) {
      final String name = entity.path.split(Platform.pathSeparator).last;
      if (entity is File) {
        entity.copySync('${dst.path}${Platform.pathSeparator}$name');
      } else if (entity is Directory) {
        _copyDirectory(
          entity,
          Directory('${dst.path}${Platform.pathSeparator}$name'),
        );
      }
    }
  }

  // ── 版本专属配置 / 收藏 ───────────────────
  Map<String, dynamic> versionConfig(String versionId) {
    final Map<String, dynamic> cfg = VersionConfig.load(_mcDir, versionId);
    cfg['id'] = versionId;
    return cfg;
  }

  void saveVersionConfig(String versionId, Map<String, dynamic> values) {
    if (versionId.isEmpty) return;
    VersionConfig.save(_mcDir, versionId, values);
    _installedInfoCache = null;
    _notify();
  }

  void toggleFavorite(String versionId) {
    final List<String> favorites = AppConfig.instance.favorites();
    if (!favorites.remove(versionId)) favorites.add(versionId);
    AppConfig.instance.saveFavorites(favorites);
    _installedInfoCache = null;
    _notify();
  }

  // ── 内部实现 ─────────────────────────────
  /// 扫描 versions 目录：只有 client.jar + natives + assetIndex 齐全才算已安装。
  /// 缺文件的旧版本会重新显示「安装」按钮，点击后只补下缺失部分。
  void _rescanInstalled() {
    _installedInfoCache = null;
    final List<String> installed = <String>[];
    final Directory versionsDir = Directory('${_mcDir.path}/versions');
    if (versionsDir.existsSync()) {
      for (final FileSystemEntity entity in versionsDir.listSync()) {
        if (entity is! Directory) continue;
        final String id = entity.path.split(Platform.pathSeparator).last;
        if (VersionFiles.isComplete(_mcDir, id)) {
          installed.add(id);
        }
      }
    }
    installed.sort(VersionConfig.compareVersionDesc);

    if (!listEquals(installed, _installed)) {
      _installed = installed;
      _notify();
    } else {
      _installed = installed;
    }
  }

  static String _errorText(Object error) {
    if (error is DownloadException) return error.message;
    return error.toString();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
