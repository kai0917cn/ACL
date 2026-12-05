import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../download/mrpack_installer.dart';

/// 扫描到的单个 Mod：自述 ID + 声明的必需前置。
class ScannedMod {
  const ScannedMod({
    required this.file,
    required this.modId,
    required this.depends,
  });

  final File file;
  final String modId;
  final Set<String> depends;
}

/// 扫描结果：已安装 ID 集合 + 缺失前置集合。
class ModScanResult {
  const ModScanResult({
    required this.installedIds,
    required this.missingIds,
    required this.scanned,
  });

  final Set<String> installedIds;
  final Set<String> missingIds;
  final int scanned;

  bool get hasMissing => missingIds.isNotEmpty;
}

/// Mod 缺失前置自动检测：
/// 扫描版本 mods 目录下全部 .jar，读 jar 内自述文件
/// （Fabric: fabric.mod.json / Forge: META-INF/mods.toml），
/// 提取 modId 与必需依赖，与已安装 ID 对比找出缺失项。
/// 损坏的 jar 直接跳过，不抛错。
class ModDependencyChecker {
  ModDependencyChecker._();

  /// 这些是平台基础依赖，不算"缺失前置"。
  static const Set<String> _baseDeps = <String>{
    'minecraft',
    'java',
    'fabricloader',
    'fabric',
    'fabric-api',
    'forge',
    'neoforge',
    'quilt_loader',
    'quilted_fabric_api',
    'mixinextras',
  };

  /// 对指定版本执行完整检测；返回缺失前置集合。
  static Future<ModScanResult> check(
    Directory mcDir,
    String versionId,
  ) async {
    final Directory modsDir = resolveModsDir(mcDir, versionId);
    final List<ScannedMod> mods = await scanMods(modsDir);
    final Set<String> installed =
        mods.map((ScannedMod m) => m.modId).toSet();
    final Set<String> missing = <String>{};
    for (final ScannedMod mod in mods) {
      for (final String dep in mod.depends) {
        if (_baseDeps.contains(dep)) continue;
        if (installed.contains(dep)) continue;
        missing.add(dep);
      }
    }
    return ModScanResult(
      installedIds: installed,
      missingIds: missing,
      scanned: mods.length,
    );
  }

  /// 扫描 mods 目录：读每个 .jar 的自述文件，损坏跳过。
  static Future<List<ScannedMod>> scanMods(Directory modsDir) async {
    if (!modsDir.existsSync()) return <ScannedMod>[];
    final List<ScannedMod> out = <ScannedMod>[];
    final List<File> jars = modsDir
        .listSync(followLinks: false)
        .whereType<File>()
        .where((File f) =>
            f.path.toLowerCase().endsWith('.jar') &&
            !f.path.toLowerCase().endsWith('.jar.disabled'))
        .toList();
    for (final File jar in jars) {
      try {
        final ScannedMod? mod = _scanJar(jar);
        if (mod != null) out.add(mod);
      } catch (_) {
        // 损坏 / 非标准 jar：跳过，不影响检测其余 Mod
      }
    }
    return out;
  }

  static ScannedMod? _scanJar(File jar) {
    final Archive? archive = _openZip(jar);
    if (archive == null) return null;
    // Fabric：fabric.mod.json
    final ArchiveFile? fabricJson = _find(archive, 'fabric.mod.json');
    if (fabricJson != null) {
      final ScannedMod? mod = _parseFabric(fabricJson.content as List<int>);
      if (mod != null) return mod;
    }
    // Forge / NeoForge：META-INF/mods.toml（老版用 mods.json 忽略）
    final ArchiveFile? toml = _find(archive, 'META-INF/mods.toml');
    if (toml != null) {
      final ScannedMod? mod = _parseToml(utf8.decode(
        toml.content as List<int>,
        allowMalformed: true,
      ));
      if (mod != null) return mod;
      return null;
    }
    // Quilt：quilt.mod.json 与 fabric 结构相似
    final ArchiveFile? quiltJson = _find(archive, 'quilt.mod.json');
    if (quiltJson != null) {
      final ScannedMod? mod = _parseFabric(quiltJson.content as List<int>);
      if (mod != null) return mod;
    }
    return null;
  }

  static Archive? _openZip(File jar) {
    try {
      return ZipDecoder().decodeBytes(jar.readAsBytesSync());
    } catch (_) {
      return null;
    }
  }

  static ArchiveFile? _find(Archive archive, String path) {
    for (final ArchiveFile f in archive.files) {
      if (f.name == path || f.name == p.posix.joinAll(path.split('/'))) {
        return f;
      }
      if (f.name.toLowerCase() == path.toLowerCase()) return f;
    }
    return null;
  }

  /// fabric.mod.json / quilt.mod.json：id + depends（对象或数组）。
  static ScannedMod? _parseFabric(List<int> bytes) {
    try {
      final Object? decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return null;
      final String id = (decoded['id'] ?? '').toString();
      if (id.isEmpty) return null;
      return ScannedMod(
        file: File(''),
        modId: id,
        depends: _stringSet(decoded['depends']),
      );
    } catch (_) {
      return null;
    }
  }

  static Set<String> _stringSet(Object? raw) {
    if (raw is Map) {
      return raw.keys.map((Object? k) => k.toString()).toSet();
    }
    if (raw is List) {
      return raw.map((Object? e) => e.toString()).toSet();
    }
    return <String>{};
  }

  /// META-INF/mods.toml：
  /// [[mods]] 段的 modId = 自身 ID；
  /// [[dependencies.xxx]] 段的 modId + type="required"/mandatory=true = 必需前置。
  static ScannedMod? _parseToml(String text) {
    String? selfId;
    final Set<String> deps = <String>{};
    // 按双中括号段头切分
    final RegExp header = RegExp(r'^\s*\[\[\s*([^\]]+?)\s*\]\]\s*$');
    String currentHeader = '';
    final List<String> sectionLines = <String>[];
    void flush() {
      final Map<String, String> kv = _kv(sectionLines.join('\n'));
      final bool isDepSection =
          currentHeader.startsWith('dependencies');
      if (!isDepSection && currentHeader == 'mods') {
        selfId ??= kv['modid'];
      } else if (isDepSection) {
        final String required = (kv['type'] ?? 'required').toLowerCase();
        final bool mandatory = kv['mandatory'] == 'true';
        if (required == 'required' || mandatory) {
          final String depId = kv['modid'] ?? '';
          if (depId.isNotEmpty) deps.add(depId);
        }
      }
      sectionLines.clear();
    }

    for (final String line in text.split('\n')) {
      final RegExpMatch? m = header.firstMatch(line);
      if (m != null) {
        flush();
        currentHeader = m.group(1)!.trim();
        continue;
      }
      if (currentHeader.isNotEmpty) sectionLines.add(line);
    }
    flush();

    if (selfId == null || selfId!.isEmpty) return null;
    return ScannedMod(
      file: File(''),
      modId: selfId!,
      depends: deps,
    );
  }

  /// 粗粒度 key = "value" 解析（够用即可，不追求完整 TOML）。
  static Map<String, String> _kv(String block) {
    final Map<String, String> out = <String, String>{};
    final RegExp re = RegExp(r'([A-Za-z0-9_.-]+)\s*=\s*"([^"]*)"');
    for (final RegExpMatch m in re.allMatches(block)) {
      out[m.group(1)!.toLowerCase()] = m.group(2)!;
    }
    return out;
  }
}
