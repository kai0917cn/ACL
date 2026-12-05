import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:archive/archive.dart';

import '../java/java_locator.dart';
import '../network/downloader.dart';
import 'loader_repository.dart';
import 'version_config.dart';
import 'version_files.dart';
import 'version_installer.dart';

/// 下载中心提交的一整套安装配置。
class InstallPlan {
  const InstallPlan({
    required this.mcVersion,
    required this.mcVersionJsonUrl,
    required this.versionName,
    required this.loader,
    this.loaderVersion,
    this.loaderMeta = const <String, dynamic>{},
    this.fabricApiVersion,
    this.optifine,
    this.isolated = true,
  });

  final String mcVersion;
  final String mcVersionJsonUrl;
  final String versionName;
  final LoaderKind loader;
  final String? loaderVersion;

  /// Fabric 条目里的 intermediary 版本等附加信息。
  final Map<String, dynamic> loaderMeta;
  final String? fabricApiVersion;
  final OptiFineVersion? optifine;
  final bool isolated;
}

typedef InstallProgressCallback = void Function(
  String stage,
  int done,
  int total,
);

class _FileTask {
  const _FileTask({required this.url, required this.dest, this.size = 0});

  final String url;
  final File dest;
  final int size;
}

/// 下载中心的安装引擎（对齐 backend/loader_installer.py 并扩展 Quilt/OptiFine/API）：
///
/// 1. 原版底座（client.jar + libraries + natives + assets）
/// 2. 加载器
///    - Fabric / Quilt：meta profile 与原版 JSON 合并，补下载加载器库
///    - Forge / NeoForge：下载官方 installer，用 Java 静默安装
/// 3. 附加组件
///    - Fabric API：下载到 mods（按需版本隔离）
///    - OptiFine：Fabric/Quilt 装 OptiFabric + OptiFine；Forge 直接放 mods；
///      原版则调起官方安装器
class LoaderInstaller {
  LoaderInstaller({required this.mcDir, required this.downloader});

  final Directory mcDir;
  final Downloader downloader;

  static const String _fabricMeta = 'https://meta.fabricmc.net/v2';
  static const String _quiltMeta = 'https://meta.quiltmc.org/v3';

  Future<String> install(
    InstallPlan plan, {
    required InstallProgressCallback onProgress,
  }) async {
    _validate(plan);

    // 1. 原版底座
    if (!VersionFiles.isComplete(mcDir, plan.mcVersion)) {
      onProgress('安装 Minecraft ${plan.mcVersion} 原版底座', 0, 0);
      final VersionInstaller base = VersionInstaller(
        mcDir: mcDir,
        downloader: downloader,
      );
      await base.install(
        plan.mcVersion,
        plan.mcVersionJsonUrl,
        onPhase: (String phase) {
          onProgress(
            phase == 'core' ? '下载原版核心文件' : '下载原版资源文件',
            0,
            0,
          );
        },
        onProgress: (int done, int total) {
          onProgress('下载原版文件', done, total);
        },
      );
    }

    // 纯原版且没有附加组件：直接复用原版目录
    if (plan.loader == LoaderKind.vanilla && plan.optifine == null) {
      return plan.mcVersion;
    }

    final String versionId = _uniqueVersionId(
      _sanitizeVersionName(
        plan.versionName.isEmpty ? plan.mcVersion : plan.versionName,
      ),
    );

    String installedId;
    switch (plan.loader) {
      case LoaderKind.fabric:
      case LoaderKind.quilt:
        installedId = await _installFabricLike(
          plan,
          versionId,
          onProgress,
        );
      case LoaderKind.forge:
      case LoaderKind.neoforge:
        installedId = await _installForgeLike(
          plan,
          versionId,
          onProgress,
        );
      case LoaderKind.vanilla:
        // 原版 + OptiFine：官方安装器会自己创建版本目录
        installedId = await _installOptiFineVanilla(
          plan,
          versionId,
          onProgress,
        );
    }

    // 3. 附加组件
    if (plan.loader.isFabricLike) {
      if (plan.fabricApiVersion != null && plan.fabricApiVersion!.isNotEmpty) {
        await _installFabricApi(plan, installedId, onProgress);
      }
      if (plan.optifine != null) {
        await _installOptiFineAsMods(
          plan,
          installedId,
          onProgress,
          needOptiFabric: true,
        );
      }
    } else if (plan.loader == LoaderKind.forge && plan.optifine != null) {
      await _installOptiFineAsMods(
        plan,
        installedId,
        onProgress,
        needOptiFabric: false,
      );
    }

    VersionConfig.save(mcDir, installedId, <String, dynamic>{
      'name': installedId,
      'category':
          plan.loader == LoaderKind.vanilla ? 'OptiFine' : plan.loader.category,
      'isolated': plan.isolated,
    });
    return installedId;
  }

  void _validate(InstallPlan plan) {
    if (plan.loader == LoaderKind.neoforge && plan.optifine != null) {
      throw const DownloadException('NeoForge 暂不支持与 OptiFine 组合安装');
    }
    if (!plan.loader.isFabricLike &&
        plan.fabricApiVersion != null &&
        plan.fabricApiVersion!.isNotEmpty) {
      throw const DownloadException('Fabric API 仅适用于 Fabric / Quilt 版本');
    }
    if (plan.loader == LoaderKind.forge) {
      final List<int> numbers = _numbersOf(plan.mcVersion);
      if (numbers.length >= 2 && numbers[1] < 13) {
        throw const DownloadException('旧版 Forge（1.12 及更早）请手动安装');
      }
    }
    if (plan.loader != LoaderKind.vanilla &&
        (plan.loaderVersion == null || plan.loaderVersion!.isEmpty)) {
      throw DownloadException('请选择 ${plan.loader.label} 版本');
    }
  }

  // ── Fabric / Quilt ────────────────────────
  Future<String> _installFabricLike(
    InstallPlan plan,
    String versionId,
    InstallProgressCallback onProgress,
  ) async {
    final String mc = plan.mcVersion;
    final Map<String, dynamic>? parent = VersionFiles.readJson(mcDir, mc);
    if (parent == null) {
      throw DownloadException('请先安装 Minecraft $mc 原版');
    }

    onProgress('获取 ${plan.loader.label} 版本配置…', 0, 0);
    final String loaderVersion = plan.loaderVersion!;
    // Fabric / Quilt 的 profile 接口都只接受 game + loader 两个版本号，
    // 不能拼 intermediary（会 404）。
    final String profileUrl = plan.loader == LoaderKind.fabric
        ? '$_fabricMeta/versions/loader/$mc/$loaderVersion/profile/json'
        : '$_quiltMeta/versions/loader/$mc/$loaderVersion/profile/json';
    final Map<String, dynamic> profile = await downloader.fetchJson(
      profileUrl,
      timeout: const Duration(seconds: 25),
    );

    // 合并：沿用原版 id 之外的字段，加载器覆盖 mainClass / arguments，
    // 并保留 inheritsFrom 供安装完整性与后续启动继承使用。
    final Map<String, dynamic> merged = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(parent)) as Map,
    );
    merged['id'] = versionId;
    merged['inheritsFrom'] = mc;
    if (profile['mainClass'] is String) {
      merged['mainClass'] = profile['mainClass'];
    }
    if (profile['arguments'] is Map) {
      merged['arguments'] = profile['arguments'];
    }
    if (profile['minecraftArguments'] is String) {
      merged['minecraftArguments'] = profile['minecraftArguments'];
    }
    if (profile['type'] is String) merged['type'] = profile['type'];

    final List<dynamic> libraries = merged['libraries'] is List
        ? List<dynamic>.from(merged['libraries'])
        : <dynamic>[];
    final Set<String> existingNames = <String>{
      for (final Object? lib in libraries)
        if (lib is Map && lib['name'] is String) lib['name'] as String,
    };
    final List<Map<String, dynamic>> extraLibraries = <Map<String, dynamic>>[];
    final Object? profileLibraries = profile['libraries'];
    if (profileLibraries is List) {
      for (final Object? raw in profileLibraries) {
        if (raw is! Map) continue;
        final Map<String, dynamic> lib = Map<String, dynamic>.from(raw);
        final Object? name = lib['name'];
        if (name is! String || name.isEmpty) continue;
        if (existingNames.contains(name)) continue;
        existingNames.add(name);
        libraries.add(lib);
        extraLibraries.add(lib);
      }
    }
    merged['libraries'] = libraries;

    // 下载加载器自己新增的库
    final List<_FileTask> tasks = <_FileTask>[];
    for (final Map<String, dynamic> lib in extraLibraries) {
      if (!_rulesAllow(lib['rules'])) continue;
      final Map<String, dynamic> artifact =
          _asMap(_asMap(lib['downloads'])['artifact']);
      final Object? url = artifact['url'];
      final Object? path = artifact['path'];
      if (url is String &&
          url.isNotEmpty &&
          path is String &&
          path.isNotEmpty) {
        tasks.add(
          _FileTask(
            url: url,
            dest: File('${mcDir.path}/libraries/$path'),
            size: _asInt(artifact['size']),
          ),
        );
        continue;
      }
      final Object? baseUrl = lib['url'];
      final String? relative = _mavenPath(lib['name']);
      if (baseUrl is String && baseUrl.isNotEmpty && relative != null) {
        tasks.add(
          _FileTask(
            url: '${baseUrl.replaceAll(RegExp(r'/+$'), '')}/$relative',
            dest: File('${mcDir.path}/libraries/$relative'),
          ),
        );
      }
    }

    int done = 0;
    onProgress('下载 ${plan.loader.label} 依赖', 0, tasks.length);
    await _runPool(tasks, 8, (_FileTask task) async {
      final bool ready = await task.dest.exists() &&
          (task.size == 0 || await task.dest.length() == task.size);
      if (!ready) {
        await downloader.downloadFile(task.url, task.dest);
      }
      done++;
      onProgress('下载 ${plan.loader.label} 依赖', done, tasks.length);
    });

    // 依赖全部就绪后再落盘 JSON，避免半成品被扫描成“已安装”
    final Directory versionDir = Directory('${mcDir.path}/versions/$versionId');
    await versionDir.create(recursive: true);
    await File('${versionDir.path}/$versionId.json')
        .writeAsString(jsonEncode(merged));
    return versionId;
  }

  // ── Forge / NeoForge ─────────────────────
  Future<String> _installForgeLike(
    InstallPlan plan,
    String versionId,
    InstallProgressCallback onProgress,
  ) async {
    final String version = plan.loaderVersion!;
    final String url = plan.loader == LoaderKind.forge
        ? LoaderRepository.forgeInstallerUrl(version)
        : LoaderRepository.neoforgeInstallerUrl(version);
    final String lower = plan.loader.label.toLowerCase();

    final String? java = await JavaLocator.pickForInstaller();
    if (java == null) {
      throw const DownloadException(
        '未找到可用 Java，Forge / NeoForge 安装器需要 Java 17+',
      );
    }

    final Directory tempDir = Directory('${mcDir.path}/ACL-temp');
    await tempDir.create(recursive: true);
    final File installerFile = File(
      '${tempDir.path}/$lower-${_safeFilePart(version)}-installer.jar',
    );
    onProgress('下载 ${plan.loader.label} 安装包…', 0, 0);
    await downloader.downloadFile(url, installerFile);
    // 官方安装器直连 maven.neoforged.net 在国内经常超时，
    // 先把 install_profile 里声明的依赖用镜像补齐，安装器会自动跳过已存在文件。
    await _prefetchInstallerLibraries(
      installerFile,
      plan.loader,
      onProgress,
    );

    onProgress(
      '运行 ${plan.loader.label} 安装程序（可能需要几分钟）…',
      0,
      0,
    );
    // Forge / NeoForge 安装器要求目录里存在启动器配置文件
    await _ensureLauncherProfiles();
    final DateTime startedAt = DateTime.now();
    final StringBuffer output = StringBuffer();
    final Process process = await Process.start(
      java,
      <String>[
        '-jar',
        installerFile.path,
        '--installClient',
        mcDir.path,
      ],
      workingDirectory: mcDir.path,
    );
    final StreamSubscription<String> outSub =
        process.stdout.transform(utf8.decoder).listen(output.write);
    final StreamSubscription<String> errSub =
        process.stderr.transform(utf8.decoder).listen(output.write);
    int exitCode;
    try {
      exitCode = await process.exitCode.timeout(
        const Duration(minutes: 20),
        onTimeout: () {
          process.kill();
          return -1;
        },
      );
    } finally {
      await outSub.cancel();
      await errSub.cancel();
      try {
        if (await installerFile.exists()) await installerFile.delete();
      } catch (_) {
        // 临时安装包删不掉不影响结果
      }
    }
    if (exitCode != 0) {
      final String fullOutput = output.toString();
      final String tail = fullOutput.length > 400
          ? fullOutput.substring(fullOutput.length - 400)
          : fullOutput;
      throw DownloadException(
        exitCode == -1
            ? '${plan.loader.label} 安装超时'
            : '${plan.loader.label} 安装失败（exit $exitCode）：$tail',
      );
    }

    // 找到安装器刚生成的版本目录
    // 1.20.1 的 NeoForge 沿用 Forge 命名（形如 1.20.1-forge-47.x）
    final String marker =
        plan.loader == LoaderKind.neoforge && version.startsWith('1.20.1-')
            ? 'forge'
            : lower;
    String? created;
    DateTime? newest;
    final Directory versionsDir = Directory('${mcDir.path}/versions');
    if (versionsDir.existsSync()) {
      for (final FileSystemEntity entity in versionsDir.listSync()) {
        if (entity is! Directory) continue;
        final String name = entity.path.split(Platform.pathSeparator).last;
        // 新版 NeoForge 的目录名形如 neoforge-21.11.48，不含 Minecraft 版本号
        final bool requireMc = plan.loader != LoaderKind.neoforge;
        if (!name.toLowerCase().contains(marker) ||
            (requireMc && !name.contains(plan.mcVersion))) {
          continue;
        }
        final File jsonFile = File('${entity.path}/$name.json');
        if (!jsonFile.existsSync()) continue;
        final DateTime modified = jsonFile.lastModifiedSync();
        if (modified.isBefore(startedAt)) continue;
        if (newest == null || modified.isAfter(newest)) {
          newest = modified;
          created = name;
        }
      }
    }
    if (created == null) {
      throw const DownloadException(
        '安装完成但未找到新版本目录，请刷新版本列表查看',
      );
    }

    String finalId = created;
    if (created != versionId) {
      final Directory target = Directory('${mcDir.path}/versions/$versionId');
      if (target.existsSync()) {
        throw DownloadException('版本名 $versionId 已存在，请换一个名称');
      }
      final Directory source = Directory('${mcDir.path}/versions/$created');
      await source.rename(target.path);

      // 同步重命名 json / jar，保证 <id>.json 约定成立
      for (final String ext in <String>['json', 'jar']) {
        final File oldFile = File('${target.path}/$created.$ext');
        if (await oldFile.exists()) {
          await oldFile.rename('${target.path}/$versionId.$ext');
        }
      }
      final File jsonFile = File('${target.path}/$versionId.json');
      if (await jsonFile.exists()) {
        final Object? decoded = jsonDecode(await jsonFile.readAsString());
        if (decoded is Map) {
          final Map<String, dynamic> json = Map<String, dynamic>.from(decoded);
          json['id'] = versionId;
          await jsonFile.writeAsString(jsonEncode(json));
        }
      }
      finalId = versionId;
    }
    return finalId;
  }

  // ── OptiFine ─────────────────────────────
  Future<String> _installOptiFineVanilla(
    InstallPlan plan,
    String versionId,
    InstallProgressCallback onProgress,
  ) async {
    final OptiFineVersion optifine = plan.optifine!;
    final String? java = await JavaLocator.pickForInstaller();
    if (java == null) {
      throw const DownloadException('未找到可用 Java，无法运行 OptiFine 安装器');
    }

    final Directory tempDir = Directory('${mcDir.path}/ACL-temp');
    await tempDir.create(recursive: true);
    final File installerFile =
        File('${tempDir.path}/${_safeFilePart(optifine.filename)}');
    onProgress('下载 OptiFine 安装包…', 0, 0);
    await downloader.downloadFile(
      LoaderRepository.optifineUrl(plan.mcVersion, optifine),
      installerFile,
    );

    onProgress('已启动 OptiFine 安装器，请在窗口内点击 Install…', 0, 0);
    await _ensureLauncherProfiles();
    final Process process = await Process.start(
      java,
      <String>['-jar', installerFile.path],
      workingDirectory: mcDir.path,
    );
    final int exitCode = await process.exitCode.timeout(
      const Duration(minutes: 30),
      onTimeout: () {
        process.kill();
        return -1;
      },
    );
    try {
      if (await installerFile.exists()) await installerFile.delete();
    } catch (_) {
      // 忽略临时文件清理失败
    }
    if (exitCode != 0) {
      throw const DownloadException('OptiFine 安装器未正常完成');
    }

    // 找出 OptiFine 生成的版本目录
    String? created;
    DateTime? newest;
    final Directory versionsDir = Directory('${mcDir.path}/versions');
    for (final FileSystemEntity entity in versionsDir.listSync()) {
      if (entity is! Directory) continue;
      final String name = entity.path.split(Platform.pathSeparator).last;
      if (!name.toLowerCase().contains('optifine') ||
          !name.contains(plan.mcVersion)) {
        continue;
      }
      final File jsonFile = File('${entity.path}/$name.json');
      if (!jsonFile.existsSync()) continue;
      final DateTime modified = jsonFile.lastModifiedSync();
      if (newest == null || modified.isAfter(newest)) {
        newest = modified;
        created = name;
      }
    }
    if (created == null) {
      throw const DownloadException(
        'OptiFine 安装完成但未找到版本目录，请刷新版本列表查看',
      );
    }

    if (created == versionId) return created;
    final Directory target = Directory('${mcDir.path}/versions/$versionId');
    if (target.existsSync()) {
      throw DownloadException('版本名 $versionId 已存在，请换一个名称');
    }
    await Directory('${mcDir.path}/versions/$created').rename(target.path);
    for (final String ext in <String>['json', 'jar']) {
      final File oldFile = File('${target.path}/$created.$ext');
      if (await oldFile.exists()) {
        await oldFile.rename('${target.path}/$versionId.$ext');
      }
    }
    final File jsonFile = File('${target.path}/$versionId.json');
    if (await jsonFile.exists()) {
      final Object? decoded = jsonDecode(await jsonFile.readAsString());
      if (decoded is Map) {
        final Map<String, dynamic> json = Map<String, dynamic>.from(decoded);
        json['id'] = versionId;
        await jsonFile.writeAsString(jsonEncode(json));
      }
    }
    return versionId;
  }

  Future<void> _installOptiFineAsMods(
    InstallPlan plan,
    String installedId,
    InstallProgressCallback onProgress, {
    required bool needOptiFabric,
  }) async {
    final OptiFineVersion optifine = plan.optifine!;
    final Directory mods = _modsDirectory(installedId, plan.isolated);
    await mods.create(recursive: true);

    onProgress('下载 OptiFine…', 0, 0);
    final File jar =
        File('${mcDir.path}/ACL-temp/${_safeFilePart(optifine.filename)}');
    await downloader.downloadFile(
      LoaderRepository.optifineUrl(plan.mcVersion, optifine),
      jar,
    );
    await jar.copy('${mods.path}/${optifine.filename}');

    if (needOptiFabric) {
      onProgress('下载 OptiFabric 兼容层…', 0, 0);
      final RemoteModFile? optifabric =
          await LoaderRepository.optifabric(downloader, plan.mcVersion);
      if (optifabric == null) {
        throw DownloadException(
          'Minecraft ${plan.mcVersion} 没有可用的 OptiFabric 版本',
        );
      }
      await downloader.downloadFile(
        optifabric.url,
        File('${mods.path}/${optifabric.filename}'),
      );
    }
  }

  // ── Fabric API ───────────────────────────
  Future<void> _installFabricApi(
    InstallPlan plan,
    String installedId,
    InstallProgressCallback onProgress,
  ) async {
    final String version = plan.fabricApiVersion!;
    final Directory mods = _modsDirectory(installedId, plan.isolated);
    await mods.create(recursive: true);
    onProgress('下载 Fabric API…', 0, 0);
    await downloader.downloadFile(
      LoaderRepository.fabricApiUrl(version),
      File('${mods.path}/fabric-api-$version.jar'),
    );
  }

  Directory _modsDirectory(String versionId, bool isolated) {
    return isolated
        ? Directory('${mcDir.path}/versions/$versionId/mods')
        : Directory('${mcDir.path}/mods');
  }

  // ── 通用工具 ─────────────────────────────
  /// 解析安装器里的 install_profile.json / version.json，把声明的库
  /// 用镜像预先下到 libraries 目录；失败的条目留给安装器自己重试。
  Future<void> _prefetchInstallerLibraries(
    File installerJar,
    LoaderKind kind,
    InstallProgressCallback onProgress,
  ) async {
    final List<_FileTask> tasks = <_FileTask>[];
    final Set<String> seen = <String>{};
    try {
      final Archive archive = ZipDecoder().decodeBytes(
        await installerJar.readAsBytes(),
      );
      for (final String name in <String>[
        'install_profile.json',
        'version.json',
      ]) {
        ArchiveFile? entry;
        for (final ArchiveFile file in archive.files) {
          if (file.isFile &&
              (file.name == name || file.name.endsWith('/$name'))) {
            entry = file;
            break;
          }
        }
        if (entry == null) continue;
        final Object? decoded = jsonDecode(
          utf8.decode(entry.content as List<int>),
        );
        if (decoded is! Map) continue;
        final Object? libraries = decoded['libraries'];
        if (libraries is! List) continue;
        for (final Object? raw in libraries) {
          final Map<String, dynamic> lib = _asMap(raw);
          final Map<String, dynamic> artifact =
              _asMap(_asMap(lib['downloads'])['artifact']);
          final Object? url = artifact['url'];
          final String? path = artifact['path'] is String
              ? artifact['path'] as String
              : _mavenPath(lib['name']);
          if (url is! String || url.isEmpty || path == null || path.isEmpty) {
            continue;
          }
          if (!seen.add(path)) continue;
          tasks.add(
            _FileTask(
              url: url,
              dest: File('${mcDir.path}/libraries/$path'),
              size: _asInt(artifact['size']),
            ),
          );
        }
      }
    } catch (_) {
      return; // 安装器结构异常时交给安装器自己处理
    }
    if (tasks.isEmpty) return;

    onProgress('准备 ${kind.label} 安装依赖', 0, tasks.length);
    await _runPool(tasks, 8, (_FileTask task) async {
      try {
        final bool ready = await task.dest.exists() &&
            (task.size == 0 || await task.dest.length() == task.size);
        if (!ready) {
          await downloader.downloadFile(task.url, task.dest);
        }
      } catch (_) {
        // 单个依赖失败不阻塞，安装器运行时会自己重试
      }
    });
  }

  /// Forge / NeoForge / OptiFine 安装器都要求目录里已有启动器配置文件，
  /// 缺失时补一个最小可用的 launcher_profiles.json。
  Future<void> _ensureLauncherProfiles() async {
    final File file = File('${mcDir.path}/launcher_profiles.json');
    if (await file.exists()) return;
    await file.writeAsString(
      jsonEncode(<String, dynamic>{
        'profiles': <String, dynamic>{},
        'settings': <String, dynamic>{},
        'version': 3,
      }),
    );
  }

  Future<void> _runPool<T>(
    List<T> items,
    int maxWorkers,
    Future<void> Function(T item) work,
  ) async {
    if (items.isEmpty) return;
    int next = 0;
    final List<String> errors = <String>[];
    Future<void> worker() async {
      while (true) {
        final int index = next;
        next++;
        if (index >= items.length) return;
        try {
          await work(items[index]);
        } catch (error) {
          if (errors.isEmpty) errors.add('$error');
        }
      }
    }

    final int count = math.min(maxWorkers, items.length);
    await Future.wait(<Future<void>>[
      for (int i = 0; i < count; i++) worker(),
    ]);
    if (errors.isNotEmpty) throw DownloadException(errors.first);
  }

  static bool _rulesAllow(Object? rawRules) {
    if (rawRules is! List || rawRules.isEmpty) return true;
    bool allowed = true;
    for (final Object? raw in rawRules) {
      final Map<String, dynamic> rule = _asMap(raw);
      final Map<String, dynamic> os = _asMap(rule['os']);
      bool matches = true;
      if (os.isNotEmpty) {
        final Object? name = os['name'];
        matches = (name is String ? name : VersionFiles.osName) ==
            VersionFiles.osName;
      }
      if (matches) allowed = rule['action'] == 'allow';
    }
    return allowed;
  }

  /// com.example:art:1.0[:cls] → com/example/art/1.0/art-1.0[-cls].jar
  static String? _mavenPath(Object? name) {
    if (name is! String) return null;
    final List<String> parts = name.split(':');
    if (parts.length < 3) return null;
    final String group = parts[0];
    final String artifact = parts[1];
    final String version = parts[2];
    final String classifier = parts.length > 3 ? '-${parts[3]}' : '';
    return '${group.replaceAll('.', '/')}/$artifact/$version'
        '/$artifact-$version$classifier.jar';
  }

  static Map<String, dynamic> _asMap(Object? value) {
    return value is Map
        ? Map<String, dynamic>.from(value)
        : <String, dynamic>{};
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static List<int> _numbersOf(String value) {
    return <int>[
      for (final RegExpMatch match in RegExp(r'\d+').allMatches(value))
        int.parse(match.group(0)!),
    ];
  }

  static String _sanitizeVersionName(String value) {
    String name = value
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '-')
        .replaceAll(RegExp(r'\s+$'), '')
        .trim();
    if (name.isEmpty || name == '.' || name == '..') return 'custom-version';
    return name;
  }

  static String _safeFilePart(String value) {
    return value.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
  }

  String _uniqueVersionId(String base) {
    String candidate = base;
    int index = 2;
    while (Directory('${mcDir.path}/versions/$candidate').existsSync()) {
      candidate = '$base-$index';
      index++;
    }
    return candidate;
  }
}
