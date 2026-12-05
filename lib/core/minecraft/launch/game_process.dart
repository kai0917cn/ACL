import 'dart:convert';
import 'dart:io';

/// 崩溃关键词 → 中文提示（对齐旧 launcher 的崩溃分析表，精简常用项）。
const Map<String, String> _crashKeywords = <String, String>{
  'Could not find or load main class': '找不到主类，版本文件可能损坏，请重新安装',
  'Error occurred during initialization of VM':
      'Java 虚拟机初始化失败，请检查内存设置与 Java 版本',
  'UnsupportedClassVersionError': 'Java 版本过低，请安装更高版本的 Java',
  'java.lang.OutOfMemoryError': '内存不足，请调大最大内存或减少 Mod',
  'Unable to locate assets': '资源文件缺失，请验证版本完整性或重新安装',
  'GLFW error': '显卡驱动或 OpenGL 异常，请更新显卡驱动',
  'Pixel format not accelerated': '显卡不支持硬件加速，请更新驱动或安装 OptiFine',
  'java.lang.ClassNotFoundException': '缺少类，可能是 Mod 冲突或文件缺失',
  'Mixin apply failed': 'Mod 加载失败，可能存在 Mod 冲突或版本不匹配',
  'ExitCode': '游戏异常退出',
};

/// 运行中的游戏进程。
class RunningGame {
  RunningGame._(this.process, this.exitCode, this.logFile);

  final Process process;
  final Future<int> exitCode;
  final File logFile;

  /// 进程结束后的崩溃原因（正常退出为 null）。
  String? crashReason;
}

/// 启动游戏进程：合并 stdout/stderr 写入日志文件，退出时做关键词分析。
class GameProcess {
  GameProcess._();

  static Future<RunningGame> start({
    required String java,
    required List<String> args,
    required String workingDirectory,
    required Directory logsDir,
    void Function(String line)? onLog,
  }) async {
    logsDir.createSync(recursive: true);
    final File logFile =
        File('${logsDir.path}${Platform.pathSeparator}ACL-launch-latest.log');
    final IOSink sink = logFile.openWrite(mode: FileMode.write);

    final Process process = await Process.start(
      java,
      args,
      workingDirectory: workingDirectory,
    );

    void pipe(Stream<List<int>> stream) {
      stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((String line) {
        sink.writeln(line);
        onLog?.call(line);
      });
    }

    pipe(process.stdout);
    pipe(process.stderr);

    final Future<int> exitCodeFuture = process.exitCode.then((int code) async {
      await sink.flush();
      await sink.close();
      return code;
    });

    return RunningGame._(process, exitCodeFuture, logFile);
  }

  /// 根据退出码与日志做崩溃分析（进程退出后调用）。
  static String? analyzeCrash(int exitCode, File logFile) {
    if (exitCode == 0) return null;
    String text = '';
    try {
      text = logFile.readAsStringSync();
    } catch (_) {
      return '游戏异常退出（退出码 $exitCode）';
    }
    for (final MapEntry<String, String> e in _crashKeywords.entries) {
      if (text.contains(e.key)) return e.value;
    }
    if (exitCode < 0) {
      return '游戏进程崩溃（退出码 $exitCode），可能是 Mod 冲突或显卡问题，详见日志';
    }
    return '游戏异常退出（退出码 $exitCode），详见 logs/ACL-launch-latest.log';
  }
}
