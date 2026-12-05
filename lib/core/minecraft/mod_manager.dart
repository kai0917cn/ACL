import 'dart:io';

import '../download/mrpack_installer.dart' show resolveModsDir;
import '../platform/platform_shell.dart';

/// 一个已扫描到的 Mod 文件。
class ModItem {
  const ModItem({
    required this.fileName,
    required this.display,
    required this.enabled,
    required this.sizeBytes,
  });

  /// 磁盘上的真实文件名：启用时 `xxx.jar`，禁用时 `xxx.jar.disabled`。
  final String fileName;

  /// 展示名（去掉 `.disabled` 后缀），用于搜索与列表显示。
  final String display;

  final bool enabled;
  final int sizeBytes;
}

/// Mod 管理后端（对齐 backend/mod_manager.py）：
/// 按版本隔离配置定位 mods 目录，扫描 `.jar` / `.jar.disabled`，
/// 重命名切换启停，删除文件，在资源管理器中打开目录。
class ModManager {
  ModManager(this._mcDir);

  final Directory _mcDir;

  /// 该版本的 mods 目录（隔离 → versions/<id>/mods，否则根 mods）。
  Directory modsDir(String versionId) => resolveModsDir(_mcDir, versionId);

  /// 扫描 mods 目录，返回启用状态排序的列表（启用在前，按名称字母序）。
  List<ModItem> listMods(String versionId) {
    final Directory dir = modsDir(versionId);
    if (!dir.existsSync()) return <ModItem>[];

    final List<ModItem> items = <ModItem>[];
    try {
      for (final FileSystemEntity entity in dir.listSync()) {
        if (entity is! File) continue;
        final String name = entity.path.split(Platform.pathSeparator).last;
        final bool disabled = name.endsWith('.jar.disabled');
        final bool isJar = name.endsWith('.jar');
        if (!isJar && !disabled) continue;
        final String display = disabled
            ? name.substring(0, name.length - '.disabled'.length)
            : name;
        items.add(
          ModItem(
            fileName: name,
            display: display,
            enabled: !disabled,
            sizeBytes: entity.lengthSync(),
          ),
        );
      }
    } catch (_) {
      // 目录刚被删除等异常：返回空列表
      return <ModItem>[];
    }

    items.sort((ModItem a, ModItem b) {
      if (a.enabled != b.enabled) return a.enabled ? -1 : 1;
      return a.display.toLowerCase().compareTo(b.display.toLowerCase());
    });
    return items;
  }

  /// 切换启停：启用时去掉 `.disabled`，禁用时加上。目标已存在则失败。
  Future<bool> setEnabled(
      String versionId, String fileName, bool enabled) async {
    final Directory dir = modsDir(versionId);
    final File current = File('${dir.path}${Platform.pathSeparator}$fileName');
    if (!current.existsSync()) return false;

    final String targetName = enabled
        ? fileName.substring(0, fileName.length - '.disabled'.length)
        : '$fileName.disabled';
    final File target = File('${dir.path}${Platform.pathSeparator}$targetName');
    if (target.existsSync()) return false;

    try {
      await current.rename(target.path);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 删除 mod 文件。
  Future<bool> remove(String versionId, String fileName) async {
    final File file =
        File('${modsDir(versionId).path}${Platform.pathSeparator}$fileName');
    if (!file.existsSync()) return false;
    try {
      await file.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 在资源管理器中打开该版本的 mods 目录。
  Future<bool> openFolder(String versionId) =>
      PlatformShell.openFolder(modsDir(versionId).path);
}
