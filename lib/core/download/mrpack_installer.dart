import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import '../minecraft/version_config.dart';
import '../network/downloader.dart';
import 'modrinth_repository.dart';

/// 按版本的隔离配置决定 mods 目录位置（对齐 mod_manager.resolve_mods_dir）：
/// 隔离版本 → versions/<id>/mods，否则 → 根 mods。
Directory resolveModsDir(Directory mcDir, String versionId) {
  final Map<String, dynamic> cfg = VersionConfig.load(mcDir, versionId);
  final bool isolated = cfg['isolated'] == true;
  if (isolated) {
    return Directory(
      '${mcDir.path}${Platform.pathSeparator}versions'
      '${Platform.pathSeparator}$versionId'
      '${Platform.pathSeparator}mods',
    );
  }
  return Directory('${mcDir.path}${Platform.pathSeparator}mods');
}

/// 解析 .mrpack 并执行导入：
/// 1. 读取 mrpack.index.json（CurseForge 格式直接拒绝）
/// 2. 校验依赖的 Minecraft 版本已安装、提示缺失的加载器
/// 3. 下载所有 client 端文件到 mods 目录
/// 4. 释放 overrides 到游戏根目录
///
/// 对齐 backend/download_center.py 的 MrpackWorker。
class MrpackInstaller {
  MrpackInstaller({required this.mcDir, required this.downloader});

  final Directory mcDir;
  final Downloader downloader;

  static const Map<String, String> _headers = <String, String>{
    'User-Agent': 'AuroraCraftLauncherPlus/0.1 (contact via github)',
    'Accept': 'application/json',
  };
  static const String _api = 'https://api.modrinth.com/v2';

  /// 导入结果：整合包名、依赖的 MC 版本、需要用户注意的提示。
  Future<MrpackResult> install(
    String packPath, {
    required void Function(String stage, int done, int total) onProgress,
  }) async {
    final File pack = File(packPath);
    if (!pack.existsSync()) {
      throw Exception('整合包文件不存在：$packPath');
    }

    onProgress('读取整合包清单…', 0, 0);
    final Archive archive = ZipDecoder().decodeBytes(await pack.readAsBytes());

    // 找到清单文件（兼容带子目录前缀的打包）
    ArchiveFile? indexFile;
    bool hasCurseforge = false;
    for (final ArchiveFile file in archive.files) {
      if (!file.isFile) continue;
      final String name = file.name;
      if (name.endsWith('mrpack.index.json')) indexFile = file;
      if (name.endsWith('manifest-mcurse.json') ||
          name.endsWith('manifest.json')) {
        hasCurseforge = true;
      }
    }
    if (indexFile == null) {
      if (hasCurseforge) {
        throw Exception(
          '这是 CurseForge 整合包，需要官方 API key 才能自动下载，'
          '请改用 Modrinth 整合包或手动放入 Mod',
        );
      }
      throw Exception('不是有效的 Modrinth 整合包（.mrpack）');
    }

    final Object? decoded =
        jsonDecode(utf8.decode(indexFile.content as List<int>));
    if (decoded is! Map) {
      throw Exception('整合包清单格式错误');
    }
    final Map<String, dynamic> index = Map<String, dynamic>.from(decoded);

    // 校验 Minecraft 版本
    final Map<String, dynamic> deps = Map<String, dynamic>.from(
        index['dependencies'] is Map
            ? index['dependencies'] as Map
            : <String, dynamic>{});
    final String mcVersion = (deps['minecraft'] as String?) ?? '';
    if (mcVersion.isEmpty) {
      throw Exception('整合包缺少 Minecraft 版本信息');
    }
    final File baseJson = File(
      '${mcDir.path}${Platform.pathSeparator}versions'
      '${Platform.pathSeparator}$mcVersion'
      '${Platform.pathSeparator}$mcVersion.json',
    );
    if (!baseJson.existsSync()) {
      throw Exception('请先在【原版版本】安装 Minecraft $mcVersion');
    }

    // 检查加载器是否已装（仅提示，不阻断）
    final List<String> warnings = <String>[];
    final List<String> installedNames = <String>[];
    final Directory versionsDir =
        Directory('${mcDir.path}${Platform.pathSeparator}versions');
    if (versionsDir.existsSync()) {
      for (final FileSystemEntity entity in versionsDir.listSync()) {
        if (entity is Directory) {
          installedNames.add(entity.path.split(Platform.pathSeparator).last);
        }
      }
    }
    deps.forEach((String loader, Object? ver) {
      if (loader == 'minecraft' || ver == null || '$ver'.isEmpty) return;
      final String key = loader.replaceAll('-loader', '');
      final bool found = installedNames.any(
        (String name) =>
            name.toLowerCase().contains(key.toLowerCase()) ||
            name.toLowerCase().contains('neoforge'),
      );
      if (!found) {
        warnings.add('该整合包需要 $loader $ver，若未装请到加载器页安装');
      }
    });

    // overrides 目录名（默认 "overrides"）
    final String overrides = (index['overrides'] as String?) ?? 'overrides';
    final List<ArchiveFile> overrideFiles = archive.files
        .where((ArchiveFile f) =>
            f.isFile &&
            (f.name == '$overrides/' || f.name.startsWith('$overrides/')))
        .where((ArchiveFile f) => !f.name.endsWith('/'))
        .toList();

    final Object? rawFiles = index['files'];
    final List<Map<String, dynamic>> files = rawFiles is List
        ? rawFiles
            .whereType<Map>()
            .map((Map e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    final int total = files.length + overrideFiles.length;
    int done = 0;
    onProgress('', 0, total);

    // 下载文件到 mods 目录（按该 MC 版本的隔离配置决定位置）
    final Directory modsDir = _resolveModsDir(mcVersion);
    await modsDir.create(recursive: true);

    for (final Map<String, dynamic> item in files) {
      final bool clientEnv = (item['env'] is Map)
          ? (item['env'] as Map)['client'] != 'unsupported'
          : true;
      if (!clientEnv) {
        done++;
        onProgress('下载 Mod：跳过服务端文件', done, total);
        continue;
      }
      final String? fileId =
          (item['file_id'] as String?) ?? (item['project_id'] as String?);
      String? url;
      String filename = '';
      if (fileId != null && fileId.isNotEmpty) {
        final ModrinthFile? resolved = await _resolveVersionFile(fileId);
        if (resolved != null) {
          url = resolved.url;
          filename = resolved.filename;
        }
      }
      // 标准 MR 格式直接给了 downloads 列表
      if (url == null) {
        final Object? downloads = item['downloads'];
        if (downloads is List && downloads.isNotEmpty) {
          url = downloads.first as String?;
        }
        final Object? path = item['path'];
        filename = path is String && path.isNotEmpty
            ? path.split(Platform.pathSeparator).last.split('/').last
            : (item['filename'] as String? ?? '');
      }
      if (url == null || url.isEmpty || filename.isEmpty) {
        done++;
        onProgress('下载 Mod：跳过无法解析的文件', done, total);
        continue;
      }
      final String rel = (item['path'] as String?)?.isNotEmpty == true
          ? (item['path'] as String)
          : filename;
      final File dest = File('${modsDir.path}${Platform.pathSeparator}'
          '${rel.replaceAll('/', Platform.pathSeparator)}');
      onProgress('下载 Mod：$filename', done, total);
      await downloader.downloadFile(url, dest);
      done++;
      onProgress('下载 Mod：$filename', done, total);
    }

    // 释放 overrides 到游戏根目录
    if (overrideFiles.isNotEmpty) {
      onProgress('释放整合包配置文件…', done, total);
      for (final ArchiveFile file in overrideFiles) {
        final String rel = file.name.substring(overrides.length + 1);
        if (rel.isEmpty) continue;
        final File dest = File(
          '${mcDir.path}${Platform.pathSeparator}'
          '${rel.replaceAll('/', Platform.pathSeparator)}',
        );
        await dest.parent.create(recursive: true);
        await dest.writeAsBytes(file.content as List<int>);
        done++;
        onProgress('释放整合包配置文件…', done, total);
      }
    }

    return MrpackResult(
      name: (index['name'] as String?) ?? pack.uri.pathSegments.last,
      mcVersion: mcVersion,
      warnings: warnings,
    );
  }

  /// 按版本的隔离配置决定 mods 目录位置。
  Directory _resolveModsDir(String mcVersion) =>
      resolveModsDir(mcDir, mcVersion);

  Future<ModrinthFile?> _resolveVersionFile(String versionId) async {
    final Object? decoded = await downloader.fetchJsonValue(
      '$_api/version/$versionId',
      headers: _headers,
    );
    if (decoded is! Map) return null;
    final Object? files = decoded['files'];
    if (files is! List || files.isEmpty) return null;
    final Map<String, dynamic> entry =
        Map<String, dynamic>.from(files.first as Map);
    final String? url = entry['url'] as String?;
    final String? filename = entry['filename'] as String?;
    if (url == null || url.isEmpty || filename == null) return null;
    return ModrinthFile(url: url, filename: filename);
  }
}

class MrpackResult {
  const MrpackResult({
    required this.name,
    required this.mcVersion,
    required this.warnings,
  });

  final String name;
  final String mcVersion;
  final List<String> warnings;
}
