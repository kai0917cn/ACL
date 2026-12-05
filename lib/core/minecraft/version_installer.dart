import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:archive/archive.dart';

import '../network/downloader.dart';

/// 单条下载任务：远程地址 / 落盘位置 / 期望大小（0 表示不校验）。
class _DownloadTask {
  const _DownloadTask({
    required this.url,
    required this.dest,
    required this.size,
  });

  final String url;
  final File dest;
  final int size;
}

/// 逐行翻译 backend/downloader.py + backend/asset_manager.py：
/// 两阶段安装 —— 核心文件（client.jar、libraries、natives）→ 资源文件（assetIndex、objects）。
///
/// libraries / client.jar 用 8 路并发，assets 用 16 路并发；
/// 已存在且大小匹配的文件直接跳过，重复安装几乎秒完成。
class VersionInstaller {
  VersionInstaller({required this.mcDir, required this.downloader});

  final Directory mcDir;
  final Downloader downloader;

  static const int _coreWorkers = 8;
  static const int _assetWorkers = 16;
  static const String _resourcesUrl =
      'https://resources.download.minecraft.net';

  String get _osName {
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'osx';
    return 'linux';
  }

  /// 完整安装流程：核心文件 → 资源文件。
  Future<void> install(
    String versionId,
    String versionJsonUrl, {
    required void Function(int done, int total) onProgress,
    required void Function(String phase) onPhase,
  }) async {
    await _installCore(
      versionId,
      versionJsonUrl,
      onProgress: onProgress,
    );
    // 对齐 Python _on_core_done：切到 assets 阶段并清零进度
    onPhase('assets');
    onProgress(0, 0);
    await repairAssets(versionId, onProgress: onProgress);
  }

  // ── 阶段 1：client.jar + libraries + natives ──────────────
  Future<void> _installCore(
    String versionId,
    String versionJsonUrl, {
    required void Function(int done, int total) onProgress,
  }) async {
    final Map<String, dynamic> versionJson =
        await downloader.fetchJson(versionJsonUrl);

    final List<_DownloadTask> tasks = <_DownloadTask>[];

    // client.jar
    final Map<String, dynamic> client =
        _asMap(_asMap(versionJson['downloads'])['client']);
    final Object? clientUrl = client['url'];
    if (clientUrl is String && clientUrl.isNotEmpty) {
      tasks.add(
        _DownloadTask(
          url: clientUrl,
          dest: File(
            '${mcDir.path}/versions/$versionId/$versionId.jar',
          ),
          size: _asInt(client['size']),
        ),
      );
    }

    // libraries（仅含 artifact 的库；natives 在下方单独处理）
    final List<dynamic> libraries = _asList(versionJson['libraries']);
    for (final Object? raw in libraries) {
      final Map<String, dynamic> lib = _asMap(raw);
      final Map<String, dynamic> artifact =
          _asMap(_asMap(lib['downloads'])['artifact']);
      final Object? url = artifact['url'];
      final Object? path = artifact['path'];
      if (url is! String || url.isEmpty || path is! String || path.isEmpty) {
        continue;
      }
      tasks.add(
        _DownloadTask(
          url: url,
          dest: File('${mcDir.path}/libraries/$path'),
          size: _asInt(artifact['size']),
        ),
      );
    }

    // 当前系统的 natives 分类包（如 lwjgl-*-natives-windows）
    final List<File> nativesJars = <File>[];
    for (final Object? raw in libraries) {
      final Map<String, dynamic> lib = _asMap(raw);
      final Object? classifier = _asMap(lib['natives'])[_osName];
      if (classifier is! String || classifier.isEmpty) continue;
      if (!_rulesAllow(lib['rules'])) continue;
      final Map<String, dynamic> entry = _asMap(
        _asMap(_asMap(lib['downloads'])['classifiers'])[classifier],
      );
      final Object? url = entry['url'];
      final Object? path = entry['path'];
      if (url is! String || url.isEmpty || path is! String || path.isEmpty) {
        continue;
      }
      final File jar = File('${mcDir.path}/libraries/$path');
      tasks.add(
        _DownloadTask(
          url: url,
          dest: jar,
          size: _asInt(entry['size']),
        ),
      );
      nativesJars.add(jar);
    }

    // 版本 JSON 落盘（启动器 / 资源阶段都要读）
    final Directory versionDir = Directory('${mcDir.path}/versions/$versionId');
    await versionDir.create(recursive: true);
    await File('${versionDir.path}/$versionId.json')
        .writeAsString(jsonEncode(versionJson));

    final int total = tasks.length;
    int done = 0;
    onProgress(0, total);
    await _runPool(tasks, _coreWorkers, (_DownloadTask task) async {
      final bool complete = await task.dest.exists() &&
          (task.size == 0 || await task.dest.length() == task.size);
      if (!complete) {
        await downloader.downloadFile(task.url, task.dest);
      }
      done++;
      onProgress(done, total);
    });

    // 解压 natives 到 versions/{id}/natives（启动时 -Djava.library.path 指向这里）
    if (nativesJars.isNotEmpty) {
      final Directory nativesDir = Directory('${versionDir.path}/natives');
      await nativesDir.create(recursive: true);
      for (final File jar in nativesJars) {
        if (!(await jar.exists())) continue;
        final Archive archive = ZipDecoder().decodeBytes(
          await jar.readAsBytes(),
        );
        for (final ArchiveFile file in archive.files) {
          if (!file.isFile) continue;
          final String name = file.name.replaceAll('\\', '/');
          // 跳过 META-INF 与可能的路径穿越
          if (name.startsWith('META-INF')) continue;
          if (name.startsWith('/') || name.contains('..')) continue;
          final File out = File('${nativesDir.path}/$name');
          await out.parent.create(recursive: true);
          await out.writeAsBytes(
            file.content as List<int>,
            flush: false,
          );
        }
      }
    }
  }

  // ── 阶段 2：assets 索引 + objects（按哈希去重）────────────
  /// 资源校验 + 补漏下载：对照 assetIndex 检查 objects，缺的自动补。
  /// 启动游戏前调用可修复「安装时下载不完整」导致的进游戏闪退（-1）。
  Future<void> repairAssets(
    String versionId, {
    required void Function(int done, int total) onProgress,
  }) async {
    final File versionJsonPath = File(
      '${mcDir.path}/versions/$versionId/$versionId.json',
    );
    if (!(await versionJsonPath.exists())) return;

    Map<String, dynamic> versionJson;
    try {
      final Object? decoded = jsonDecode(await versionJsonPath.readAsString());
      if (decoded is! Map) return;
      versionJson = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }

    final Map<String, dynamic> assetIndex = _asMap(versionJson['assetIndex']);
    final Object? indexId = assetIndex['id'];
    final Object? indexUrl = assetIndex['url'];
    if (indexId is! String ||
        indexId.isEmpty ||
        indexUrl is! String ||
        indexUrl.isEmpty) {
      return; // 该版本没有 assets 索引
    }

    // 1. 索引文件 assets/indexes/{id}.json
    final File indexPath = File('${mcDir.path}/assets/indexes/$indexId.json');
    final bool indexReady =
        await indexPath.exists() && await indexPath.length() > 0;
    if (!indexReady) {
      await downloader.downloadFile(indexUrl, indexPath);
    }

    // 1.7.2 及更早的 virtual 版本：游戏用索引即可，无 objects
    if (assetIndex['virtual'] == true) return;

    // 2. objects 按哈希去重（同一哈希只下载一次）
    Map<String, dynamic> index;
    try {
      final Object? decoded = jsonDecode(await indexPath.readAsString());
      if (decoded is! Map) return;
      index = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }
    final Map<String, dynamic> objects = _asMap(index['objects']);

    final Map<String, int> unique = <String, int>{}; // hash -> size
    objects.forEach((String _, Object? value) {
      final Map<String, dynamic> obj = _asMap(value);
      final Object? hash = obj['hash'];
      if (hash is! String || hash.isEmpty) return;
      unique.putIfAbsent(hash, () => _asInt(obj['size']));
    });

    // 已存在且大小匹配的跳过，得到真正需要下载的清单
    final List<MapEntry<String, int>> todo = <MapEntry<String, int>>[];
    for (final MapEntry<String, int> entry in unique.entries) {
      final File dest = File(
        '${mcDir.path}/assets/objects/${entry.key.substring(0, 2)}'
        '/${entry.key}',
      );
      final bool complete = await dest.exists() &&
          (entry.value == 0 || await dest.length() == entry.value);
      if (!complete) todo.add(entry);
    }

    final int total = unique.length;
    int done = unique.length - todo.length; // 已满足的数量
    onProgress(done, total);
    if (todo.isEmpty) return;

    await _runPool(
      todo,
      _assetWorkers,
      (MapEntry<String, int> entry) async {
        final String hash = entry.key;
        final File dest = File(
          '${mcDir.path}/assets/objects/${hash.substring(0, 2)}/$hash',
        );
        await downloader.downloadFile(
          '$_resourcesUrl/${hash.substring(0, 2)}/$hash',
          dest,
        );
        done++;
        onProgress(done, total);
      },
    );
  }

  // ── 并发池：首个错误保留，全部任务跑完后统一抛出 ─────────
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

  /// 评估 Mojang 库 rules（只匹配 os.name，忽略 version/arch 细节）。
  bool _rulesAllow(Object? rawRules) {
    if (rawRules is! List || rawRules.isEmpty) return true;
    bool allowed = true;
    for (final Object? raw in rawRules) {
      final Map<String, dynamic> rule = _asMap(raw);
      final Map<String, dynamic> os = _asMap(rule['os']);
      bool matches = true;
      if (os.isNotEmpty) {
        final Object? name = os['name'];
        matches = (name is String ? name : _osName) == _osName;
      }
      if (matches) allowed = rule['action'] == 'allow';
    }
    return allowed;
  }

  static Map<String, dynamic> _asMap(Object? value) {
    return value is Map
        ? Map<String, dynamic>.from(value)
        : <String, dynamic>{};
  }

  static List<dynamic> _asList(Object? value) {
    return value is List ? value : const <dynamic>[];
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}
