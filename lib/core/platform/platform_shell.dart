import 'dart:io';

/// 调用系统文件管理器打开目录（对齐老版 launcher.py 的 QDesktopServices.openUrl）。
///
/// 零插件方案：Windows 上直接 `explorer.exe <path>`，由系统接管。
class PlatformShell {
  PlatformShell._();

  /// 在系统文件管理器中打开给定目录；目录不存在时静默失败返回 false。
  /// Windows: explorer / macOS: open / Linux: xdg-open
  static Future<bool> openFolder(String path) async {
    final Directory dir = Directory(path);
    if (!dir.existsSync()) return false;
    try {
      final List<String> cmd;
      if (Platform.isMacOS) {
        cmd = <String>['open', path];
      } else if (Platform.isWindows) {
        cmd = <String>['explorer', path];
      } else {
        cmd = <String>['xdg-open', path];
      }
      final ProcessResult result = await Process.run(
        cmd.first,
        cmd.sublist(1),
      );
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// 打开某个文件所在的父目录（mod 删除/查看时定位到 mods 文件夹）。
  static Future<bool> openParentOf(String filePath) async {
    final File file = File(filePath);
    if (!file.existsSync()) return false;
    return openFolder(file.parent.path);
  }
}
