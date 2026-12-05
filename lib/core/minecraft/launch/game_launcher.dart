import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../auth/account_manager.dart';
import '../../storage/app_config.dart';
import '../../network/downloader.dart';
import '../version_files.dart';
import '../version_installer.dart';
import '../version_manager.dart';
import 'command_builder.dart';
import 'game_process.dart';

/// 游戏启动编排：校验完整性 → 构建命令 → 拉起进程 → 退出分析。
class GameLauncher {
  GameLauncher(this.versions, this.account);

  final VersionManager versions;
  final AccountManager account;

  RunningGame? _running;
  bool get isRunning => _running != null;

  /// 下载（或复用）authlib-injector.jar；失败返回 null。
  /// 源：GitHub API 取最新 release 资产。
  Future<String?> _ensureAuthlibInjector(Directory mcDir) async {
    final File jar = File('${mcDir.path}${Platform.pathSeparator}'
        'authlib-injector.jar');
    if (jar.existsSync() && jar.lengthSync() > 1024) return jar.path;
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      // 1. 取最新 release 的下载地址
      final HttpClientRequest req = await client.getUrl(
        Uri.parse(
            'https://api.github.com/repos/yushijinhun/authlib-injector/releases/latest'),
      );
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'AuroraCraftLauncher');
      final HttpClientResponse resp = await req.close();
      if (resp.statusCode != 200) return null;
      final String body = await utf8.decoder.bind(resp).join();
      final Object? decoded = jsonDecode(body);
      String? url;
      if (decoded is Map && decoded['assets'] is List) {
        for (final Object? a in decoded['assets'] as List) {
          if (a is Map &&
              (a['name'] as String? ?? '').startsWith('authlib-injector-') &&
              (a['name'] as String? ?? '').endsWith('.jar')) {
            url = (a['browser_download_url'] ?? '').toString();
            break;
          }
        }
      }
      if (url == null || url.isEmpty) return null;
      // 2. 下载 jar
      final HttpClientRequest req2 = await client.getUrl(Uri.parse(url));
      final HttpClientResponse resp2 = await req2.close();
      if (resp2.statusCode != 200) return null;
      final List<int> bytes = await resp2.fold<List<int>>(
        <int>[],
        (List<int> p, List<int> c) => p..addAll(c),
      );
      if (bytes.isEmpty) return null;
      await jar.parent.create(recursive: true);
      await jar.writeAsBytes(bytes, flush: true);
      return jar.path;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> launch(String versionId,
      {ValueChanged<String>? onStatus}) async {
    if (_running != null) {
      onStatus?.call('游戏已在运行中');
      return;
    }
    try {
      onStatus?.call('正在准备启动 $versionId…');
      if (!VersionFiles.isComplete(versions.gameDir, versionId)) {
        throw StateError('版本 $versionId 文件不完整，请在「下载」页重新安装');
      }
      // 资产补漏：安装时下载不完整的 objects 会导致游戏内崩溃（退出码 -1）
      onStatus?.call('正在校验游戏资源…');
      final VersionInstaller installer = VersionInstaller(
        mcDir: versions.gameDir,
        downloader: Downloader(),
      );
      await installer.repairAssets(versionId,
          onProgress: (int done, int total) {
        if (total > 0 && done < total) {
          onStatus?.call('补全缺失资源 $done/$total…');
        }
      });
      final Map<String, dynamic> cfg = versions.versionConfig(versionId);
      // 版本未单独配置的项，回退到全局默认（设置页里配的 Java / 内存 / 参数）。
      final Map<String, dynamic> def = AppConfig.instance.launchDefaults();
      if ((cfg['javaPath'] as String?)?.isEmpty ?? true) {
        cfg['javaPath'] = def['javaPath'];
      }
      if ((cfg['maxMemoryMb'] as int?) == 0) {
        cfg['maxMemoryMb'] = def['maxMemoryMb'];
      }
      if ((cfg['minMemoryMb'] as int?) == 0) {
        cfg['minMemoryMb'] = def['minMemoryMb'];
      }
      if ((cfg['jvmArgs'] as String?)?.isEmpty ?? true) {
        cfg['jvmArgs'] = def['jvmArgs'];
      }
      if ((cfg['gameArgs'] as String?)?.isEmpty ?? true) {
        cfg['gameArgs'] = def['gameArgs'];
      }
      // 第三方皮肤站账号：确保 authlib-injector 就绪并注入启动参数
      String? injectorPath;
      String? yggRoot;
      if (account.isYggdrasil) {
        onStatus?.call('正在准备 authlib-injector…');
        injectorPath = await _ensureAuthlibInjector(versions.gameDir);
        if (injectorPath == null) {
          throw StateError('下载 authlib-injector 失败，无法使用第三方皮肤站账号启动');
        }
        yggRoot = account.yggRoot;
      }
      final LaunchCommand cmd = await CommandBuilder.build(
        mcDir: versions.gameDir,
        versionId: versionId,
        config: cfg,
        playerName: account.playerName,
        playerUuid: account.playerUuid,
        accessToken: account.accessToken,
        // 老版 launcher.py 写死 msa：authlib 会把离线的 "token:<uuid>"
        // 旧式会话串识别为有效会话；传 legacy 会导致进游戏变试玩 Demo
        userType: 'msa',
        authlibInjectorPath: injectorPath,
        yggRoot: yggRoot,
      );
      final Directory logsDir = Directory(
        '${versions.gameDir.path}${Platform.pathSeparator}logs',
      );
      onStatus?.call('正在启动 Java 进程…');
      final RunningGame game = await GameProcess.start(
        java: cmd.java,
        args: cmd.args,
        workingDirectory: cmd.workingDirectory,
        logsDir: logsDir,
      );
      _running = game;
      onStatus?.call('游戏已启动，日志：logs/ACL-launch-latest.log');
      final int code = await game.exitCode;
      game.crashReason = GameProcess.analyzeCrash(code, game.logFile);
      _running = null;
      onStatus?.call(game.crashReason ?? '游戏已退出');
    } on StateError catch (e) {
      onStatus?.call('启动失败：${e.message}');
    } catch (e) {
      onStatus?.call('启动失败：$e');
    }
  }
}
