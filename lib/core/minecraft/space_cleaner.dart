import 'dart:io';

/// 一条清理面板条目：标签 / 路径 / 大小字节。
typedef SpaceItem = ({String label, String path, int bytes});

/// 空间清理大师：递归统计 / 安全清理垃圾文件。
/// 只动 logs 与 crash-reports 的内容，保留文件夹本身，绝不碰存档。
class SpaceCleaner {
  SpaceCleaner._();

  /// 递归算目录大小（损坏/无权限的文件跳过）。
  static int dirSize(Directory dir) {
    if (!dir.existsSync()) return 0;
    int total = 0;
    try {
      for (final FileSystemEntity e in dir.listSync(followLinks: false)) {
        try {
          if (e is File) {
            total += e.lengthSync();
          } else if (e is Directory) {
            total += dirSize(e);
          }
        } catch (_) {}
      }
    } catch (_) {}
    return total;
  }

  /// 汇总面板数据：崩溃报告、日志、公共存档、各隔离版本存档。
  static List<SpaceItem> report(Directory mcDir) {
    final List<SpaceItem> out = <SpaceItem>[];
    final Directory crash = Directory('${mcDir.path}/crash-reports');
    final Directory logs = Directory('${mcDir.path}/logs');
    final Directory saves = Directory('${mcDir.path}/saves');
    out.add((
      label: '崩溃报告',
      path: crash.path,
      bytes: dirSize(crash),
    ));
    out.add((
      label: '日志文件',
      path: logs.path,
      bytes: dirSize(logs),
    ));
    out.add((
      label: '公共存档（未隔离版本共用）',
      path: saves.path,
      bytes: dirSize(saves),
    ));
    // 隔离版本各自的 saves
    final Directory versions = Directory('${mcDir.path}/versions');
    if (versions.existsSync()) {
      for (final FileSystemEntity e in versions.listSync(followLinks: false)) {
        if (e is! Directory) continue;
        final Directory vs = Directory('${e.path}/saves');
        if (!vs.existsSync()) continue;
        final int size = dirSize(vs);
        if (size == 0) continue;
        out.add((
          label: '版本 ${e.path.split(Platform.pathSeparator).last} 的存档',
          path: vs.path,
          bytes: size,
        ));
      }
    }
    return out;
  }

  /// 一键清理：删空 logs 与 crash-reports 的内容（保留文件夹），返回释放字节。
  static int cleanJunk(Directory mcDir) {
    int freed = 0;
    for (final String name in <String>['logs', 'crash-reports']) {
      final Directory dir = Directory('${mcDir.path}/$name');
      if (!dir.existsSync()) continue;
      for (final FileSystemEntity e in dir.listSync(followLinks: false)) {
        try {
          if (e is File) {
            freed += e.lengthSync();
            e.deleteSync();
          } else if (e is Directory) {
            freed += dirSize(e);
            e.deleteSync(recursive: true);
          }
        } catch (_) {
          // 单个文件被占用/无权限：跳过，不影响其余清理
        }
      }
    }
    return freed;
  }

  static String fmt(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '$bytes B';
  }
}
