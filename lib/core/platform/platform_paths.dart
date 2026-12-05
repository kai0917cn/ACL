import 'dart:io';

/// 对应 Python 端 QStandardPaths / version_manager 的路径约定。
class PlatformPaths {
  PlatformPaths._();

  /// Windows: %APPDATA%；macOS: ~/Library/Application Support
  static String get _appData {
    final String? appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      return appData;
    }
    final String? home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return '$home/Library/Application Support';
    }
    return Directory.current.path;
  }

  /// 系统配置目录（Windows 为 %APPDATA%/ACL），config.json 存放位置。
  static Directory get configDir => Directory('$_appData/ACL');

  static File get configFile => File('${configDir.path}/config.json');

  /// 头像缓存目录：沿用老工程的临时目录 avatars。
  static Directory get avatarDir =>
      Directory('${Directory.systemTemp.path}/avatars');

  /// 标准游戏根目录：Windows 优先 D:\mc（本机约定），否则 .minecraft。
  static Directory get minecraftDir {
    if (Platform.isWindows) {
      final Directory dMc = Directory('D:/mc');
      if (dMc.existsSync()) return dMc;
      return Directory('$_appData/.minecraft');
    }
    if (Platform.isMacOS) {
      final String home = Platform.environment['HOME'] ?? '';
      return Directory('$home/Library/Application Support/minecraft');
    }
    final String home = Platform.environment['HOME'] ?? '';
    return Directory('$home/.minecraft');
  }

  /// 皮肤缓存：{gameDir}/assets/skins/<玩家名>.png
  static Directory get skinsDir =>
      Directory('${minecraftDir.path}/assets/skins');
}
