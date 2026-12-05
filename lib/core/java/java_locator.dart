import 'dart:io';

/// 一个可用的 Java 运行时。
class JavaRuntime {
  const JavaRuntime({required this.path, required this.major});

  final String path;
  final int major;
}

/// 扫描本机 Java：JAVA_HOME、PATH、常见安装目录。
///
/// 用途：Forge / NeoForge 官方安装器需要 Java；OptiFine 原版安装也需要 Java。
/// 安装器优先选 Java 17+（现代 Forge 要求），找不到再退回最高版本。
class JavaLocator {
  JavaLocator._();

  static List<JavaRuntime>? _cache;

  static Future<String?> pickForInstaller() async {
    final List<JavaRuntime> runtimes = await discover();
    if (runtimes.isEmpty) return null;
    for (final JavaRuntime runtime in runtimes) {
      if (runtime.major >= 17) return runtime.path;
    }
    return runtimes.first.path;
  }

  /// 启动游戏选 Java：优先用户手动指定（校验存在且主版本达标），
  /// 否则选“满足需求的最低主版本”（够用即可，避免最新 JDK 跑老版本）。
  static Future<String?> pickForLaunch({
    required int requiredMajor,
    String? preferred,
  }) async {
    if (preferred != null && preferred.isNotEmpty) {
      if (File(preferred).existsSync()) {
        final int? major = await _majorOf(preferred);
        if (major != null && major >= requiredMajor) return preferred;
      }
    }
    final List<JavaRuntime> runtimes = await discover();
    final List<JavaRuntime> ok = runtimes
        .where((JavaRuntime r) => r.major >= requiredMajor)
        .toList()
      ..sort((JavaRuntime a, JavaRuntime b) => a.major.compareTo(b.major));
    if (ok.isNotEmpty) return ok.first.path;
    if (runtimes.isNotEmpty) return runtimes.first.path; // 兜底最高版本
    return null;
  }

  static Future<List<JavaRuntime>> discover({bool refresh = false}) async {
    if (!refresh && _cache != null) return _cache!;

    // 去重：同一个 java.exe 可能同时出现在 PATH / JAVA_HOME / 目录扫描中
    final Map<String, String> candidates = <String, String>{};

    void add(String? path) {
      if (path == null || path.isEmpty) return;
      final File file = File(path);
      if (!file.existsSync()) return;
      candidates[file.absolute.path] = path;
    }

    final String? javaHome = Platform.environment['JAVA_HOME'];
    if (javaHome != null && javaHome.isNotEmpty) {
      add(_join(javaHome, 'bin', _javaName));
    }

    // PATH 中的 java
    try {
      final ProcessResult result = Platform.isWindows
          ? await Process.run('where', <String>['java'])
          : await Process.run('which', <String>['java']);
      if (result.exitCode == 0) {
        for (final String line in '${result.stdout}'.split(RegExp(r'\r?\n'))) {
          add(line.trim());
        }
      }
    } catch (_) {
      // where/which 不可用时继续走目录扫描
    }

    // 常见发行版安装目录（只看一级子目录/bin/java.exe）
    final List<String> roots = <String>[
      'C:\\Program Files\\Java',
      'C:\\Program Files (x86)\\Java',
      'C:\\Program Files\\Eclipse Adoptium',
      'C:\\Program Files\\Microsoft',
      'C:\\Program Files\\Amazon Corretto',
      'C:\\Program Files\\Zulu',
      'C:\\Program Files\\BellSoft',
      'C:\\Program Files\\Semeru',
      _join(
        Platform.environment['LOCALAPPDATA'] ?? '',
        'Programs',
        'Eclipse Adoptium',
      ),
    ];
    for (final String root in roots) {
      if (root.isEmpty) continue;
      final Directory directory = Directory(root);
      if (!directory.existsSync()) continue;
      try {
        for (final FileSystemEntity entity in directory.listSync()) {
          if (entity is Directory) {
            add(_join(entity.path, 'bin', _javaName));
          }
        }
      } catch (_) {
        // 无权限访问的目录直接跳过
      }
    }

    final List<JavaRuntime> runtimes = <JavaRuntime>[];
    for (final String path in candidates.keys) {
      final int? major = await _majorOf(path);
      if (major != null) {
        runtimes.add(JavaRuntime(path: path, major: major));
      }
    }
    runtimes.sort(
      (JavaRuntime a, JavaRuntime b) => b.major.compareTo(a.major),
    );
    _cache = runtimes;
    return runtimes;
  }

  /// 解析 `java -version`（多数 JDK 输出到 stderr）：
  /// `openjdk version "21"` / `java version "1.8.0_401"`。
  static Future<int?> _majorOf(String path) async {
    try {
      final ProcessResult result = await Process.run(
        path,
        <String>['-version'],
        stdoutEncoding: const SystemEncoding(),
        stderrEncoding: const SystemEncoding(),
      );
      final String text = '${result.stdout}\n${result.stderr}';
      final RegExpMatch? match =
          RegExp(r'version "(\d+)(?:\.(\d+))?').firstMatch(text);
      if (match == null) return null;
      int major = int.parse(match.group(1)!);
      if (major == 1) {
        major = int.parse(match.group(2) ?? '8');
      }
      return major;
    } catch (_) {
      return null;
    }
  }

  static String get _javaName => Platform.isWindows ? 'java.exe' : 'java';

  static String _join(String base, String part1, [String? part2]) {
    final String separator = Platform.pathSeparator;
    final StringBuffer buffer = StringBuffer(base);
    if (buffer.isNotEmpty && !base.endsWith(separator)) {
      buffer.write(separator);
    }
    buffer.write(part1);
    if (part2 != null) {
      buffer.write(separator);
      buffer.write(part2);
    }
    return buffer.toString();
  }
}
