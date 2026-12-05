import 'dart:io';

import '../network/downloader.dart';
import 'mod_dependency_checker.dart';
import '../download/modrinth_repository.dart';
import '../download/mrpack_installer.dart';
import 'version_manager.dart';

/// 一键极速优化三件套：按加载器自动下载性能优化 Mod 到当前版本 mods 目录。
/// Fabric → Sodium / Lithium / Iris；Forge → Embeddium / FerriteCore / Oculus。
/// 装完自检前置，缺的顺手从 Modrinth 补齐。
class OptimizeService {
  OptimizeService._();

  static const List<String> _fabricSlugs = <String>[
    'sodium',
    'lithium',
    'iris',
  ];
  static const List<String> _forgeSlugs = <String>[
    'embeddium',
    'ferrite-core',
    'oculus',
  ];

  /// 执行优化，返回结果（下载文件名 / 提示 / 失败项）。
  static Future<OptimizeResult> optimize({
    required Directory mcDir,
    required VersionManager manager,
    required String versionId,
  }) async {
    final InstalledVersion? info = manager.installedInfo
        .where((InstalledVersion v) => v.id == versionId)
        .firstOrNull;
    if (info == null) {
      return const OptimizeResult(
        downloaded: <String>[],
        messages: <String>['未找到版本'],
        failed: <String>[],
      );
    }
    final List<String> slugs;
    final String loader;
    switch (info.category) {
      case 'Fabric':
        slugs = _fabricSlugs;
        loader = 'fabric';
        break;
      case 'Forge':
        slugs = _forgeSlugs;
        loader = 'forge';
        break;
      default:
        return const OptimizeResult(
          downloaded: <String>[],
          messages: <String>['只支持 Fabric / Forge 版本一键优化'],
          failed: <String>[],
        );
    }

    final String gv = manager.baseGameVersion(versionId);
    final Downloader downloader = Downloader();
    final ModrinthRepository repo = ModrinthRepository(downloader);
    final Directory modsDir = resolveModsDir(mcDir, versionId)
      ..createSync(recursive: true);
    final List<String> downloaded = <String>[];
    final List<String> failed = <String>[];
    final List<String> messages = <String>[];

    Future<void> installSlug(String slug) async {
      final ModrinthVersion? v =
          await _pick(repo, slug, gv, loader);
      if (v == null) {
        failed.add(slug);
        return;
      }
      await downloader.downloadFile(
        v.url,
        File('${modsDir.path}${Platform.pathSeparator}${v.filename}'),
      );
      downloaded.add(v.filename);
    }

    for (final String slug in slugs) {
      try {
        await installSlug(slug);
      } catch (_) {
        failed.add(slug);
      }
    }

    // ── 前置自检：缺啥补啥（只补一轮，用 Modrinth 搜索精确匹配 modId）──
    try {
      final ModScanResult scan = await ModDependencyChecker.check(
        mcDir,
        versionId,
      );
      for (final String depId in scan.missingIds) {
        try {
          final List<ModrinthProject> hits = await repo.search(
            query: depId,
            type: 'mod',
            limit: 10,
          );
          ModrinthProject? match;
          for (final ModrinthProject pr in hits) {
            if (pr.slug == depId || pr.id == depId) {
              match = pr;
              break;
            }
          }
          if (match == null) {
            messages.add('前置 $depId 未在 Modrinth 找到，请手动安装');
            continue;
          }
          final ModrinthVersion? v = await _pick(repo, match.id, gv, loader);
          if (v == null) {
            messages.add('前置 $depId 没有适配 $gv 的版本');
            continue;
          }
          await downloader.downloadFile(
            v.url,
            File('${modsDir.path}${Platform.pathSeparator}${v.filename}'),
          );
          downloaded.add(v.filename);
        } catch (_) {
          messages.add('前置 $depId 自动补齐失败，请手动安装');
        }
      }
    } catch (_) {}

    downloader.close();
    return OptimizeResult(
      downloaded: downloaded,
      messages: messages,
      failed: failed,
    );
  }

  /// 在 slug 对应项目的发布版本里挑一个适配 gv+loader 的（新→旧取第一个）。
  static Future<ModrinthVersion?> _pick(
    ModrinthRepository repo,
    String projectId,
    String gv,
    String loader,
  ) async {
    final List<ModrinthVersion> versions = await repo.listVersions(projectId);
    for (final ModrinthVersion v in versions) {
      if (v.gameVersions.contains(gv) && v.loaders.contains(loader)) {
        return v;
      }
    }
    return null;
  }
}

/// 优化执行结果。
class OptimizeResult {
  const OptimizeResult({
    required this.downloaded,
    required this.messages,
    required this.failed,
  });

  final List<String> downloaded;
  final List<String> messages;
  final List<String> failed;
}
