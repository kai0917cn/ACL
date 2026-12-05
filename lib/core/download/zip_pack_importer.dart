import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../minecraft/version_manager.dart';
import 'package:flutter/foundation.dart';

/// 整合包 zip「无限深潜」导入：
/// 不管压缩包里套了几层文件夹，只要递归找到同时含 mods/ 或 config/ 的
/// 目录就当整合包核心目录；以已安装版本为底，复制出独立版本并把
/// mods / config / options.txt / overrides 解压进去，自动进版本列表。
class ZipPackImporter {
  ZipPackImporter._();

  /// 导入 zip 整合包，返回新版本 id。
  ///
  /// [baseVersionId]：底版本（复制它的 json/jar 作为运行骨架）。
  static Future<String> import({
    required Directory mcDir,
    required VersionManager manager,
    required String zipPath,
    required String baseVersionId,
  }) async {
    final Archive archive =
        ZipDecoder().decodeBytes(File(zipPath).readAsBytesSync());

    // ── 1. 深潜定位核心目录：找到最浅的、其下直接有 mods/ 或 config/ 的前缀 ──
    final List<String> dirs = <String>[];
    for (final ArchiveFile f in archive.files) {
      final List<String> segs = _split(f.name);
      for (int i = 0; i < segs.length - 1; i++) {
        dirs.add(segs.sublist(0, i + 1).join('/'));
      }
    }
    String root = '';
    for (final String d in dirs) {
      final bool core = _hasChild(archive, d, 'mods') ||
          _hasChild(archive, d, 'config');
      if (core) {
        root = d;
        break;
      }
    }

    // ── 2. 复制底版本为新版本（唯一 id）──
    final String baseName = p
        .basenameWithoutExtension(zipPath)
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    String newId = baseName;
    int suffix = 2;
    final Directory versionsDir =
        Directory(p.join(mcDir.path, 'versions'));
    while (Directory(p.join(versionsDir.path, newId)).existsSync()) {
      newId = '$baseName-$suffix';
      suffix++;
    }
    await manager.duplicateVersion(baseVersionId, newId);

    // ── 3. 解压核心内容进新版本目录（隔离）──
    final Directory verDir = Directory(p.join(versionsDir.path, newId));
    int files = 0;
    for (final ArchiveFile f in archive.files) {
      if (!f.isFile) continue;
      final List<String> segs = _split(f.name);
      if (root.isNotEmpty) {
        if (segs.length <= root.split('/').length ||
            !f.name.startsWith('$root/')) {
          continue;
        }
        segs.removeRange(0, root.split('/').length);
      }
      if (segs.any((String s) => s == '..' || s.isEmpty)) continue;
      // CurseForge overrides/ 结构：剥掉 overrides 前缀后按同样规则落盘
      if (segs.isNotEmpty && segs.first == 'overrides') {
        segs.removeAt(0);
        if (segs.isEmpty) continue;
      }
      final String first = segs.first;
      final String rel = segs.join('/');
      String? destPath;
      if (first == 'mods' ||
          first == 'config' ||
          first == 'defaultconfigs' ||
          first == 'resourcepacks' ||
          first == 'shaderpacks') {
        destPath = p.join(verDir.path, rel); // 隔离：进版本目录
      } else if (segs.length == 1 && first == 'options.txt') {
        destPath = p.join(verDir.path, 'options.txt');
      }
      if (destPath == null) continue;
      final File out = File(destPath);
      await out.parent.create(recursive: true);
      await out.writeAsBytes(f.content as List<int>, flush: true);
      files++;
    }

    // ── 4. 版本配置：显示名 + 整合包分类 + 隔离 ──
    manager.saveVersionConfig(newId, <String, dynamic>{
      'name': baseName,
      'category': '整合包',
      'isolated': true,
    });
    debugPrint('ZipPackImporter: $newId <- $files files');
    return newId;
  }

  static List<String> _split(String name) =>
      name.replaceAll('\\', '/').split('/').where((String s) => s.isNotEmpty).toList();

  static bool _hasChild(Archive archive, String dir, String child) {
    final String prefix = dir.isEmpty ? '$child/' : '$dir/$child/';
    for (final ArchiveFile f in archive.files) {
      if (f.name.startsWith(prefix)) return true;
    }
    return false;
  }
}
