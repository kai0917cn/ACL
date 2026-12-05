import 'dart:convert';
import 'dart:io';

/// 版本文件完整性判断（扫描已安装版本 / 安装前判断是否跳过原版下载）。
///
/// 支持 inheritsFrom 的加载器版本：Forge/NeoForge/Fabric 合并版没有自己的
/// client.jar 与 natives，需要回退检查父版本。
class VersionFiles {
  VersionFiles._();

  static String get osName {
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'osx';
    return 'linux';
  }

  static Map<String, dynamic>? readJson(Directory mcDir, String versionId) {
    final File file = File(
      '${mcDir.path}${Platform.pathSeparator}versions'
      '${Platform.pathSeparator}$versionId'
      '${Platform.pathSeparator}$versionId.json',
    );
    if (!file.existsSync()) return null;
    try {
      final Object? decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
  }

  static bool isComplete(Directory mcDir, String versionId) {
    final Map<String, dynamic>? json = readJson(mcDir, versionId);
    if (json == null) return false;

    final String? parent = _parentOf(json);

    // client.jar：自己的，或父版本的
    bool hasJar = File(
      '${mcDir.path}/versions/$versionId/$versionId.jar',
    ).existsSync();
    if (!hasJar && parent != null) {
      hasJar = File(
        '${mcDir.path}/versions/$parent/$parent.jar',
      ).existsSync();
    }
    if (!hasJar) return false;

    // natives：自己的目录非空，或父版本的目录非空
    if (_needsNatives(json)) {
      final bool ownNatives = _dirNonEmpty(
        Directory('${mcDir.path}/versions/$versionId/natives'),
      );
      final bool parentNatives = parent != null &&
          _dirNonEmpty(
            Directory('${mcDir.path}/versions/$parent/natives'),
          );
      if (!ownNatives && !parentNatives) return false;
    }

    // assetIndex：自己的，缺失则沿用父版本的
    String? indexId = _assetIndexId(json);
    if ((indexId == null || indexId.isEmpty) && parent != null) {
      final Map<String, dynamic>? parentJson = readJson(mcDir, parent);
      if (parentJson != null) indexId = _assetIndexId(parentJson);
    }
    if (indexId != null && indexId.isNotEmpty) {
      final File indexFile = File('${mcDir.path}/assets/indexes/$indexId.json');
      if (!indexFile.existsSync() || indexFile.lengthSync() == 0) {
        return false;
      }
    }
    return true;
  }

  static String? _parentOf(Map<String, dynamic> json) {
    final Object? parent = json['inheritsFrom'];
    return parent is String && parent.isNotEmpty ? parent : null;
  }

  static String? _assetIndexId(Map<String, dynamic> json) {
    final Object? raw = json['assetIndex'];
    if (raw is! Map) return null;
    final Object? id = raw['id'];
    return id is String ? id : null;
  }

  static bool _needsNatives(Map<String, dynamic> json) {
    final Object? libraries = json['libraries'];
    if (libraries is! List) return false;
    for (final Object? raw in libraries) {
      if (raw is! Map) continue;
      final Object? natives = raw['natives'];
      if (natives is Map) {
        final Object? classifier = natives[osName];
        if (classifier is String && classifier.isNotEmpty) return true;
      }
    }
    return false;
  }

  static bool _dirNonEmpty(Directory directory) {
    if (!directory.existsSync()) return false;
    try {
      return directory.listSync().isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}
