import 'dart:io';

import 'package:flutter/foundation.dart';

import '../minecraft/version_manager.dart';
import '../platform/native_file_dialog.dart';
import 'modrinth_repository.dart';
import 'mrpack_installer.dart';
import '../network/downloader.dart';

/// 下载中心的统一调度门面（对应 backend/download_center.py 的 DownloadCenter）。
///
/// 职责：搜索 Modrinth、下载项目文件、导入本地/远程 .mrpack；
/// 同一时刻只允许一个任务，busy 时拒绝新任务并提示。
class DownloadCenter extends ChangeNotifier {
  DownloadCenter(this._manager) : _mcDir = _manager.gameDir {
    _manager.addListener(_onManagerChanged);
  }

  final VersionManager _manager;
  final Directory _mcDir;
  final Downloader _downloader = Downloader();
  late final ModrinthRepository _repo = ModrinthRepository(_downloader);

  bool _busy = false;
  String _busyKind = '';
  List<ModrinthProject> _results = <ModrinthProject>[];
  String _status = '';
  String _error = '';
  int _progressDone = 0;
  int _progressTotal = 0;
  bool _disposed = false;

  // ── 只读状态 ─────────────────────────────
  bool get busy => _busy;
  String get busyKind => _busyKind;
  List<ModrinthProject> get results =>
      List<ModrinthProject>.unmodifiable(_results);
  String get status => _status;
  String get error => _error;
  int get progressDone => _progressDone;
  int get progressTotal => _progressTotal;

  /// 当前已安装版本（搜索 / 下载目标下拉用）。
  List<InstalledVersion> get installedVersions => _manager.installedInfo;

  /// 主界面当前选中的版本（下载目标下拉的默认值）。
  String? get preferredVersionId => _manager.selectedVersionId;

  /// 游戏根目录（zip 整合包导入 / 套娃检测用）。
  Directory get mcDir => _mcDir;

  /// 版本管理器（导入新版本后 refreshInstalled 用）。
  VersionManager get manager => _manager;

  /// 已安装版本对应的底层 MC 版本号（加载器版本读 inheritsFrom）。
  String baseGameVersion(String versionId) =>
      _manager.baseGameVersion(versionId);

  void _onManagerChanged() {
    if (!_disposed) notifyListeners();
  }

  void clearError() {
    if (_error.isEmpty) return;
    _error = '';
    notifyListeners();
  }

  bool _occupy(String kind) {
    if (_busy) {
      _setError('请等待当前任务完成');
      return false;
    }
    _busy = true;
    _busyKind = kind;
    _error = '';
    _progressDone = 0;
    _progressTotal = 0;
    notifyListeners();
    return true;
  }

  void _release() {
    _busy = false;
    _busyKind = '';
    notifyListeners();
  }

  // ── 搜索 ────────────────────────────────
  Future<void> search(String query, String type, String gameVersion) async {
    if (!_occupy('search')) return;
    try {
      _setStatus('搜索中…');
      final List<ModrinthProject> hits = await _repo.search(
        query: query.trim(),
        type: type,
        gameVersion: (gameVersion.isEmpty ? null : gameVersion),
      );
      _results = hits;
      _setStatus(hits.isEmpty ? '没有找到相关内容' : '找到 ${hits.length} 个结果');
    } catch (error) {
      _setError('搜索失败：$error');
    } finally {
      _release();
    }
  }

  // ── 拉取项目全部版本（版本选择窗口用）───
  Future<List<ModrinthVersion>> listProjectVersions(String projectId) =>
      _repo.listVersions(projectId);

  // ── 下载用户在版本窗口里选中的文件 ────────
  Future<void> downloadPicked(
    String projectType,
    String targetVersionId,
    ModrinthVersion version,
  ) async {
    if (!_occupy('download:$projectType')) return;
    try {
      if (projectType == 'modpack') {
        // 先下 .mrpack 到临时目录，再走导入流程
        final Directory tempDir =
            Directory('${_mcDir.path}${Platform.pathSeparator}ACL-temp')
              ..createSync(recursive: true);
        final File dest =
            File('${tempDir.path}${Platform.pathSeparator}${version.filename}');
        _setStatus('下载整合包：${version.filename}');
        await _downloader.downloadFile(version.url, dest);
        // 已持有任务锁，交给导入流程时不再重复抢占
        await importMrpack(dest.path, deleteSource: true, alreadyHeld: true);
        return;
      }

      final Directory destDir = _destDirFor(projectType, targetVersionId)
        ..createSync(recursive: true);
      final File dest =
          File('${destDir.path}${Platform.pathSeparator}${version.filename}');
      _setStatus('下载：${version.filename}');
      _progressTotal = 1;
      _progressDone = 0;
      notifyListeners();
      await _downloader.downloadFile(version.url, dest);
      _progressDone = 1;
      _setStatus('下载完成：${version.filename}（已装入 $targetVersionId）');
      notifyListeners();
    } catch (error) {
      _setError('下载失败：$error');
    } finally {
      _release();
    }
  }

  // ── 整合包本地导入 ──────────────────────
  Future<void> importMrpackLocal() async {
    final String? path = await NativeFileDialog.pickFile(
      title: '选择 Modrinth 整合包（.mrpack）',
      filterName: 'Modrinth 整合包',
      extensions: <String>['mrpack'],
    );
    if (path == null) return;
    await importMrpack(path, deleteSource: false);
  }

  Future<void> importMrpack(
    String packPath, {
    required bool deleteSource,
    bool alreadyHeld = false,
  }) async {
    // alreadyHeld=true：调用方（downloadProject）已持有任务锁，避免自己锁死自己
    if (!alreadyHeld && !_occupy('modpack')) return;
    try {
      _setStatus('解析整合包…');
      final MrpackResult result = await MrpackInstaller(
        mcDir: _mcDir,
        downloader: _downloader,
      ).install(
        packPath,
        onProgress: (String stage, int done, int total) {
          if (stage.isNotEmpty) _setStatus(stage);
          _progressDone = done;
          _progressTotal = total;
          notifyListeners();
        },
      );
      for (final String warning in result.warnings) {
        _status = '$_status\n$warning';
      }
      _setStatus('整合包已安装：${result.name}');
    } catch (error) {
      _setError('整合包导入失败：$error');
    } finally {
      if (deleteSource) {
        try {
          final File f = File(packPath);
          if (f.existsSync()) await f.delete();
        } catch (_) {
          // 清理临时文件失败不影响结果
        }
      }
      if (!alreadyHeld) _release();
    }
  }

  // ── 工具 ────────────────────────────────
  Directory _destDirFor(String projectType, String targetVersionId) {
    switch (projectType) {
      case 'resourcepack':
        return Directory(
          '${_mcDir.path}${Platform.pathSeparator}resourcepacks',
        );
      case 'shader':
      case 'shaders':
        return Directory(
          '${_mcDir.path}${Platform.pathSeparator}shaderpacks',
        );
      default:
        return resolveModsDir(_mcDir, targetVersionId);
    }
  }

  void _setStatus(String value) {
    if (_status == value) return;
    _status = value;
    notifyListeners();
  }

  void _setError(String value) {
    _status = '';
    _error = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _manager.removeListener(_onManagerChanged);
    _downloader.close();
    super.dispose();
  }
}
