import 'dart:io';

import '../../java/java_locator.dart';
import '../version_files.dart';

/// 用平台分隔符拼接路径段。
/// （避免在字符串插值里写 `${sep}xxx`，会与 prefer/unnecessary_brace lint 冲突）
String _joinPath(String base, List<String> parts) =>
    <String>[base, ...parts].join(Platform.pathSeparator);

/// 构建完成的启动命令。
class LaunchCommand {
  const LaunchCommand({
    required this.java,
    required this.args,
    required this.workingDirectory,
    required this.versionId,
    required this.assetIndexId,
  });

  final String java;
  final List<String> args;
  final String workingDirectory;
  final String versionId;
  final String assetIndexId;
}

/// 启动参数：由 CommandBuilder 解析 version json 后填入的上下文。
class _LaunchContext {
  final Map<String, dynamic> json;
  _LaunchContext(this.json);

  String get mainClass => json['mainClass'] as String? ?? '';

  int get javaMajor {
    final Object? jv = json['javaVersion'];
    if (jv is Map) {
      final Object? major = jv['majorVersion'];
      if (major is int) return major;
    }
    // 老版本没有 javaVersion，默认按 8 处理
    return 8;
  }

  String get assetIndexId {
    final Object? ai = json['assetIndex'];
    if (ai is Map) {
      final Object? id = ai['id'];
      if (id is String) return id;
    }
    return '';
  }

  /// 现代版 arguments.jvm 中的纯字符串项（已按 rules 过滤）。
  List<String> get jvmArgs => CommandBuilder._flatten(
      json['arguments'] is Map ? (json['arguments'] as Map)['jvm'] : null);

  /// 现代版 arguments.game 项；老版本返回空，改用 minecraftArguments。
  List<String> get gameArgs => CommandBuilder._flatten(
      json['arguments'] is Map ? (json['arguments'] as Map)['game'] : null);

  String? get legacyArgs {
    final Object? v = json['minecraftArguments'];
    return v is String ? v : null;
  }
}

/// 启动命令构建器（对齐旧 launcher.py 的规则）。
class CommandBuilder {
  CommandBuilder._();

  static Future<LaunchCommand> build({
    required Directory mcDir,
    required String versionId,
    required Map<String, dynamic> config,
    required String playerName,
    required String playerUuid,
    required String accessToken,
    required String userType,
    String? authlibInjectorPath,
    String? yggRoot,
  }) async {
    final Map<String, dynamic> json = _resolveMerged(mcDir, versionId);
    final _LaunchContext ctx = _LaunchContext(json);
    if (ctx.mainClass.isEmpty) {
      throw StateError('版本 $versionId 缺少 mainClass，无法启动');
    }

    // Java 选择
    final String? preferred = config['javaPath'] as String?;
    final String? java = await JavaLocator.pickForLaunch(
      requiredMajor: ctx.javaMajor,
      preferred: preferred,
    );
    if (java == null) {
      throw StateError('未找到可用的 Java（需要 ${ctx.javaMajor}+），请在设置里指定 Java 路径');
    }

    final bool isolated = config['isolated'] == true;
    final String gameDir = isolated
        ? _joinPath(mcDir.path, <String>['versions', versionId])
        : mcDir.path;
    final String assetsDir = _joinPath(mcDir.path, <String>['assets']);
    final String libsDir = _joinPath(mcDir.path, <String>['libraries']);
    final String nativesDir = _nativesDir(mcDir, json, versionId);

    final List<String> cp = <String>[
      _clientJar(mcDir, json, versionId),
    ];
    for (final String lib in _libraryPaths(mcDir, json)) {
      final File f = File(lib);
      if (f.existsSync()) cp.add(lib);
    }
    final String classpath = cp.join(Platform.isWindows ? ';' : ':');

    // JVM 参数：现代 arguments.jvm（替换占位符）→ 回退默认
    final Map<String, String> ph = <String, String>{
      'natives_directory': nativesDir,
      'libraries_directory': libsDir,
      'library_directory': libsDir,
      'classpath': classpath,
      'classpath_separator': Platform.isWindows ? ';' : ':',
      'launcher_name': 'AuroraCraftLauncher',
      'launcher_version': '1.0',
      'version_name': versionId,
      'game_directory': gameDir,
    };

    final List<String> jvm = <String>[];
    // 第三方皮肤站：注入 authlib-injector（-javaagent 必须放最前）
    if (authlibInjectorPath != null &&
        authlibInjectorPath.isNotEmpty &&
        yggRoot != null &&
        yggRoot.isNotEmpty) {
      jvm.add('-javaagent:$authlibInjectorPath=$yggRoot');
    }
    final List<String> rawJvm = ctx.jvmArgs;
    if (rawJvm.isNotEmpty) {
      for (final String a in rawJvm) {
        final String sub = _substitute(a, ph);
        if (sub.contains(r'${')) continue; // 含未解析占位符则丢弃
        jvm.add(sub);
      }
    } else {
      jvm.add('-Djava.library.path=$nativesDir');
      jvm.add('-cp');
      jvm.add(classpath);
    }

    final int maxMem = config['maxMemoryMb'] as int? ?? 0;
    final int minMem = config['minMemoryMb'] as int? ?? 0;
    if (maxMem > 0) jvm.add('-Xmx${maxMem}M');
    if (minMem > 0) jvm.add('-Xms${minMem}M');

    final String log4j =
        _joinPath(assetsDir, <String>['log_configs', 'client-1.12.xml']);
    if (File(log4j).existsSync()) {
      jvm.add('-Dlog4j.configurationFile=$log4j');
    }

    final String? customJvm = config['jvmArgs'] as String?;
    if (customJvm != null && customJvm.trim().isNotEmpty) {
      jvm.addAll(_splitArgs(customJvm));
    }

    // 游戏参数：与老版 launcher.py 完全一致的手写固定列表。
    // 不用版本 JSON 的 arguments.game——现代版本 JSON 里没有 --userType，
    // 且规则参数（分辨率/clientId 等）老版也从不传；老版此列表被验证可正常进游戏。
    final List<String> game = <String>[
      '--username',
      playerName,
      '--version',
      versionId,
      '--gameDir',
      gameDir,
      '--assetsDir',
      assetsDir,
      '--assetIndex',
      ctx.assetIndexId,
      '--uuid',
      playerUuid,
      '--accessToken',
      accessToken,
      '--userType',
      userType,
      '--versionType',
      'ACL',
    ];
    // 版本自定义游戏参数追加
    final String? customGame = config['gameArgs'] as String?;
    if (customGame != null && customGame.trim().isNotEmpty) {
      game.addAll(_splitArgs(customGame));
    }

    return LaunchCommand(
      java: java,
      args: <String>[...jvm, ctx.mainClass, ...game],
      workingDirectory: gameDir,
      versionId: versionId,
      assetIndexId: ctx.assetIndexId,
    );
  }

  // ── 合并 inheritsFrom：父版本打底，子版本覆盖 ──
  static Map<String, dynamic> _resolveMerged(Directory mcDir, String id) {
    final Map<String, dynamic>? self = VersionFiles.readJson(mcDir, id);
    if (self == null) throw StateError('版本 $id 的 json 不存在');
    final Object? parentId = self['inheritsFrom'];
    if (parentId is! String || parentId.isEmpty) return self;

    final Map<String, dynamic> parent = _resolveMerged(mcDir, parentId);
    final Map<String, dynamic> merged = Map<String, dynamic>.from(parent);
    // 子覆盖标量
    for (final String key in <String>[
      'id',
      'mainClass',
      'minecraftArguments',
      'jar',
    ]) {
      if (self[key] != null) merged[key] = self[key];
    }
    if (self['javaVersion'] != null) {
      merged['javaVersion'] = self['javaVersion'];
    }
    if (self['assetIndex'] != null) merged['assetIndex'] = self['assetIndex'];
    if (self['downloads'] != null) merged['downloads'] = self['downloads'];

    // 库：父 + 子（按 name 去重，子优先）
    final Map<String, Map<String, dynamic>> byName =
        <String, Map<String, dynamic>>{};
    void addAll(Object? list) {
      if (list is! List) return;
      for (final Object? raw in list) {
        if (raw is! Map) continue;
        final Object? name = raw['name'];
        final String key = name is String ? name : raw.toString();
        byName[key] = Map<String, dynamic>.from(raw);
      }
    }

    addAll(parent['libraries']);
    addAll(self['libraries']);
    merged['libraries'] = byName.values.toList();

    // arguments：子覆盖整段（jvm/game 各自）
    if (self['arguments'] is Map) {
      final Map<String, dynamic> child =
          Map<String, dynamic>.from(self['arguments'] as Map);
      final Map<String, dynamic> base = merged['arguments'] is Map
          ? Map<String, dynamic>.from(merged['arguments'] as Map)
          : <String, dynamic>{};
      for (final String key in const <String>['jvm', 'game']) {
        if (child[key] == null) child[key] = base[key];
      }
      merged['arguments'] = child;
    }
    return merged;
  }

  static String _clientJar(
      Directory mcDir, Map<String, dynamic> json, String versionId) {
    final Object? downloads = json['downloads'];
    if (downloads is Map) {
      final Object? client = downloads['client'];
      if (client is Map) {
        final Object? path = client['path'];
        if (path is String && path.isNotEmpty) {
          return _joinPath(mcDir.path, <String>[path]);
        }
      }
    }
    // 回退：versions/<id>/<id>.jar
    return _joinPath(
        mcDir.path, <String>['versions', versionId, '$versionId.jar']);
  }

  static List<String> _libraryPaths(
      Directory mcDir, Map<String, dynamic> json) {
    final List<String> out = <String>[];
    final Object? libs = json['libraries'];
    if (libs is! List) return out;
    for (final Object? raw in libs) {
      if (raw is! Map) continue;
      if (!_rulesAllow(raw['rules'])) continue;
      final Object? downloads = raw['downloads'];
      if (downloads is Map) {
        final Object? artifact = downloads['artifact'];
        if (artifact is Map) {
          final Object? path = artifact['path'];
          if (path is String && path.isNotEmpty) {
            out.add(_joinPath(mcDir.path, <String>['libraries', path]));
            continue;
          }
        }
      }
      final String? rel = _mavenPath(raw['name']);
      if (rel != null) {
        out.add(_joinPath(mcDir.path, <String>['libraries', rel]));
      }
    }
    return out;
  }

  static String _nativesDir(
      Directory mcDir, Map<String, dynamic> json, String versionId) {
    String dir =
        _joinPath(mcDir.path, <String>['versions', versionId, 'natives']);
    if (!_dirNonEmpty(Directory(dir))) {
      final Object? parent = json['inheritsFrom'];
      if (parent is String) {
        dir = _joinPath(mcDir.path, <String>['versions', parent, 'natives']);
      }
    }
    return dir;
  }

  static bool _dirNonEmpty(Directory d) {
    if (!d.existsSync()) return false;
    try {
      return d.listSync().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static List<String> _flatten(Object? items) {
    if (items is! List) return const <String>[];
    final List<String> out = <String>[];
    for (final Object? item in items) {
      if (item is String) {
        out.add(item);
      } else if (item is Map) {
        if (!_rulesAllow(item['rules'])) continue;
        final Object? value = item['value'];
        if (value is String) out.add(value);
        final Object? values = item['values'];
        if (values is List) {
          for (final Object? e in values) {
            if (e is String) out.add(e);
          }
        }
      }
    }
    return out;
  }

  static bool _rulesAllow(Object? rawRules) {
    if (rawRules is! List || rawRules.isEmpty) return true;
    bool allowed = true;
    for (final Object? raw in rawRules) {
      if (raw is! Map) continue;
      final Object? os = raw['os'];
      bool matches = true;
      if (os is Map) {
        final Object? name = os['name'];
        matches = (name is String ? name : VersionFiles.osName) ==
            VersionFiles.osName;
      }
      if (matches) allowed = raw['action'] == 'allow';
    }
    return allowed;
  }

  static String? _mavenPath(Object? name) {
    if (name is! String) return null;
    final List<String> parts = name.split(':');
    if (parts.length < 3) return null;
    final String group = parts[0].replaceAll('.', '/');
    final String artifact = parts[1];
    final String version = parts[2];
    final String classifier = parts.length > 3 ? '-${parts[3]}' : '';
    return '$group/$artifact/$version/$artifact-$version$classifier.jar';
  }

  static String _substitute(String input, Map<String, String> ph) {
    return input.replaceAllMapped(RegExp(r'\$\{([^}]+)\}'), (Match m) {
      final String key = m.group(1)!;
      return ph[key] ?? m.group(0)!;
    });
  }

  /// 按空白切分参数（保留引号内的整体）。
  static List<String> _splitArgs(String input) {
    final List<String> out = <String>[];
    final StringBuffer cur = StringBuffer();
    bool inQuote = false;
    for (int i = 0; i < input.length; i++) {
      final String c = input[i];
      if (c == '"') {
        inQuote = !inQuote;
      } else if (c == ' ' && !inQuote) {
        if (cur.isNotEmpty) {
          out.add(cur.toString());
          cur.clear();
        }
      } else {
        cur.write(c);
      }
    }
    if (cur.isNotEmpty) out.add(cur.toString());
    return out;
  }
}
