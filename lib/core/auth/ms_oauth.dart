import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../platform/platform_paths.dart';

/// 对应 backend/ms_login.py：OAuth 2.0 授权码流（系统浏览器 + 本地回环回调），
/// 再走 XBL → XSTS → Minecraft → profile 整条令牌链。
///
/// 旧代码把令牌链交给 minecraft-launcher-lib 的 complete_login，
/// 这里按其协议逐请求手写实现，行为保持一致。
class MsLoginException implements Exception {
  const MsLoginException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MsAccountInfo {
  const MsAccountInfo({
    required this.name,
    required this.uuid,
    required this.accessToken,
    required this.refreshToken,
    required this.skinUrl,
    required this.skinSaved,
  });

  final String name;
  final String uuid;
  final String accessToken;
  final String refreshToken;
  final String skinUrl;
  final bool skinSaved;
}

class MsLoginSession {
  MsLoginSession({this.onStatus});

  /// Prism Launcher 公开注册的公共客户端 ID，允许 http://localhost 任意端口。
  static const String clientId = 'c36a9fb6-4f2a-41ff-90bd-ae7cc92031eb';

  static const String _tokenUrl =
      'https://login.microsoftonline.com/consumers/oauth2/v2.0/token';
  static const String _scope = 'XboxLive.signin offline_access';
  static const Duration _timeout = Duration(seconds: 300);

  final void Function(String status)? onStatus;

  bool _cancelled = false;
  HttpServer? _server;
  Completer<String>? _codeCompleter;

  /// 完整登录：打开浏览器 → 等待回环回调 → 换取令牌 → 获取玩家信息。
  Future<MsAccountInfo> login() async {
    _cancelled = false;
    final HttpServer server =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    try {
      final String redirectUri = 'http://localhost:${server.port}';
      final String verifier = _randomUrlSafe(32);
      final String challenge = _base64Url(
        sha256.convert(utf8.encode(verifier)).bytes,
      );
      final String state = _randomUrlSafe(16);
      final Uri authUrl = Uri.https(
        'login.microsoftonline.com',
        '/consumers/oauth2/v2.0/authorize',
        <String, String>{
          'client_id': clientId,
          'response_type': 'code',
          'redirect_uri': redirectUri,
          'scope': _scope,
          'state': state,
          'code_challenge': challenge,
          'code_challenge_method': 'S256',
        },
      );

      onStatus?.call('正在打开浏览器…');
      final bool opened = await _openBrowser(authUrl.toString());
      if (!opened) {
        throw const MsLoginException('无法打开默认浏览器，请检查系统默认浏览器设置。');
      }
      onStatus?.call('等待网页授权中…');

      final String code = await _receiveCode(server, state);
      if (_cancelled) throw const MsLoginException('登录已取消');

      onStatus?.call('授权成功，正在获取 Minecraft 令牌…');
      final _HttpResponse tokenRes = await _postForm(
        Uri.parse(_tokenUrl),
        <String, String>{
          'client_id': clientId,
          'grant_type': 'authorization_code',
          'code': code,
          'redirect_uri': redirectUri,
          'scope': _scope,
          'code_verifier': verifier,
        },
      );
      if (tokenRes.statusCode != 200) {
        throw MsLoginException('授权失败：${_errorDetail(tokenRes.body)}');
      }
      final Map<String, dynamic> token = _decodeMap(tokenRes.body);
      final String accessToken = token['access_token'] as String? ?? '';
      if (accessToken.isEmpty) {
        throw const MsLoginException('授权失败：微软返回的账号数据不完整。');
      }
      return await _finishTokenChain(
        accessToken,
        token['refresh_token'] as String? ?? '',
      );
    } finally {
      _codeCompleter = null;
      _server = null;
      await server.close(force: true);
    }
  }

  /// 静默刷新：只拿 refresh_token 换新令牌，不打开浏览器。
  Future<MsAccountInfo> refresh(String refreshToken) async {
    if (refreshToken.isEmpty) {
      throw const MsLoginException('缺少 refresh_token，需要重新登录');
    }
    onStatus?.call('正在刷新登录状态…');
    final _HttpResponse res = await _postForm(
      Uri.parse(_tokenUrl),
      <String, String>{
        'client_id': clientId,
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
        'scope': _scope,
      },
    );
    if (res.statusCode != 200) {
      if (_errorCode(res.body) == 'invalid_grant') {
        throw const MsLoginException('微软令牌已失效，请重新登录');
      }
      throw MsLoginException('微软令牌刷新失败：${_errorDetail(res.body)}');
    }
    final Map<String, dynamic> token = _decodeMap(res.body);
    final String accessToken = token['access_token'] as String? ?? '';
    if (accessToken.isEmpty) {
      throw const MsLoginException('微软令牌刷新失败：返回数据异常');
    }
    return _finishTokenChain(
      accessToken,
      token['refresh_token'] as String? ?? refreshToken,
    );
  }

  /// 取消登录：结束等待，回环服务立即关闭。
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final Completer<String>? completer = _codeCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(const MsLoginException('登录已取消'));
    }
    final HttpServer? server = _server;
    if (server != null) {
      unawaited(server.close(force: true));
    }
  }

  // ── 回环回调 ────────────────────────────────

  Future<String> _receiveCode(HttpServer server, String expectedState) {
    final Completer<String> completer = Completer<String>();
    _codeCompleter = completer;

    final Timer timer = Timer(_timeout, () {
      if (!completer.isCompleted) {
        completer.completeError(
          const MsLoginException('授权超时：未在 5 分钟内完成网页登录，请重试。'),
        );
      }
    });

    final StreamSubscription<HttpRequest> sub =
        server.listen((HttpRequest request) async {
      final Map<String, String> query = request.uri.queryParameters;
      String body = _waitHtml;
      if (query.containsKey('code')) {
        final String state = query['state'] ?? '';
        if (state.isNotEmpty && state != expectedState) {
          body = _failHtml;
          if (!completer.isCompleted) {
            completer.completeError(
              const MsLoginException('授权失败：状态校验不通过，请重试。'),
            );
          }
        } else {
          body = _successHtml;
          if (!completer.isCompleted) completer.complete(query['code']!);
        }
      } else if (query.containsKey('error')) {
        body = _failHtml;
        final String detail =
            query['error_description'] ?? query['error'] ?? '';
        if (!completer.isCompleted) {
          completer.completeError(MsLoginException('授权失败：$detail'));
        }
      }
      try {
        request.response.headers.contentType = ContentType.html;
        request.response.write(body);
        await request.response.close();
      } catch (_) {
        // 浏览器提前断开时忽略
      }
    });

    return completer.future.whenComplete(() async {
      timer.cancel();
      await sub.cancel();
    });
  }

  // ── 令牌链 ─────────────────────────────────

  Future<MsAccountInfo> _finishTokenChain(
    String msAccessToken,
    String refreshToken,
  ) async {
    // 1. XBL
    final _HttpResponse xblRes = await _postJson(
      'https://user.auth.xboxlive.com/user/authenticate',
      <String, dynamic>{
        'Properties': <String, dynamic>{
          'AuthMethod': 'RPS',
          'SiteName': 'user.auth.xboxlive.com',
          'RpsTicket': 'd=$msAccessToken',
        },
        'RelyingParty': 'http://auth.xboxlive.com',
        'TokenType': 'JWT',
      },
    );
    if (xblRes.statusCode != 200) {
      throw MsLoginException('Xbox Live 授权失败（HTTP ${xblRes.statusCode}）');
    }
    final Map<String, dynamic> xbl = _decodeMap(xblRes.body);
    final String xblToken = xbl['Token'] as String? ?? '';
    final String uhs = _displayClaim(xbl, 'uhs');
    if (xblToken.isEmpty || uhs.isEmpty) {
      throw const MsLoginException('Xbox Live 授权失败：返回数据异常');
    }

    // 2. XSTS
    final _HttpResponse xstsRes = await _postJson(
      'https://xsts.auth.xboxlive.com/xsts/authorize',
      <String, dynamic>{
        'Properties': <String, dynamic>{
          'SandboxId': 'RETAIL',
          'UserTokens': <String>[xblToken],
        },
        'RelyingParty': 'rp://api.minecraftservices.com/',
        'TokenType': 'JWT',
      },
    );
    if (xstsRes.statusCode != 200) {
      throw MsLoginException(_xstsError(xstsRes.body));
    }
    final Map<String, dynamic> xsts = _decodeMap(xstsRes.body);
    final String xstsToken = xsts['Token'] as String? ?? '';
    final String xuhs = _displayClaim(xsts, 'uhs');
    if (xstsToken.isEmpty || xuhs.isEmpty) {
      throw const MsLoginException('Xbox 授权失败：返回数据异常');
    }

    // 3. Minecraft 登录
    final _HttpResponse mcRes = await _postJson(
      'https://api.minecraftservices.com/authentication/login_with_xbox',
      <String, dynamic>{'identityToken': 'XBL3.0 x=$xuhs;$xstsToken'},
    );
    if (mcRes.statusCode != 200) {
      throw MsLoginException('Minecraft 授权失败（HTTP ${mcRes.statusCode}）');
    }
    final Map<String, dynamic> mc = _decodeMap(mcRes.body);
    final String mcToken = mc['access_token'] as String? ?? '';
    if (mcToken.isEmpty) {
      throw const MsLoginException('授权失败：微软返回的账号数据不完整。');
    }

    // 4. 玩家档案
    final _HttpResponse profileRes = await _send(
      'GET',
      Uri.parse('https://api.minecraftservices.com/minecraft/profile'),
      headers: <String, String>{'Authorization': 'Bearer $mcToken'},
    );
    if (profileRes.statusCode == 404) {
      throw const MsLoginException('该账号没有购买 Minecraft（或区域不受支持）');
    }
    if (profileRes.statusCode != 200) {
      throw MsLoginException(
        '获取 Minecraft 账号信息失败（HTTP ${profileRes.statusCode}）',
      );
    }
    final Map<String, dynamic> profile = _decodeMap(profileRes.body);
    final String name = profile['name'] as String? ?? '';
    final String id = profile['id'] as String? ?? '';
    if (name.isEmpty || id.isEmpty) {
      throw const MsLoginException('授权失败：微软返回的账号数据不完整。');
    }

    String skinUrl = '';
    final Object? skins = profile['skins'];
    if (skins is List && skins.isNotEmpty && skins.first is Map) {
      skinUrl = (skins.first as Map<dynamic, dynamic>)['url'] as String? ?? '';
    }
    final bool saved = await _saveSkin(skinUrl, name);

    return MsAccountInfo(
      name: name,
      uuid: _formatUuid(id),
      accessToken: mcToken,
      refreshToken: refreshToken,
      skinUrl: skinUrl,
      skinSaved: saved,
    );
  }

  /// 下载正版皮肤到 {gameDir}/assets/skins/<玩家名>.png，失败不影响登录。
  Future<bool> _saveSkin(String skinUrl, String playerName) async {
    if (skinUrl.isEmpty) return false;
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final HttpClientRequest request = await client.getUrl(Uri.parse(skinUrl));
      final HttpClientResponse response = await request.close();
      if (response.statusCode != 200) return false;
      final List<int> bytes = await response.fold<List<int>>(
        <int>[],
        (List<int> previous, List<int> chunk) => previous..addAll(chunk),
      );
      if (bytes.isEmpty) return false;
      final Directory dir = PlatformPaths.skinsDir;
      await dir.create(recursive: true);
      await File('${dir.path}/$playerName.png').writeAsBytes(bytes);
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  // ── HTTP 小工具 ────────────────────────────

  /// 用系统默认浏览器打开授权页（避免引入需要开发者模式的 url_launcher 插件）。
  static Future<bool> _openBrowser(String url) async {
    try {
      if (Platform.isWindows) {
        await Process.start(
          'rundll32',
          <String>['url.dll,FileProtocolHandler', url],
          mode: ProcessStartMode.detached,
        );
      } else if (Platform.isMacOS) {
        await Process.start('open', <String>[url],
            mode: ProcessStartMode.detached);
      } else {
        await Process.start('xdg-open', <String>[url],
            mode: ProcessStartMode.detached);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<_HttpResponse> _postJson(String url, Map<String, dynamic> payload) {
    return _send(
      'POST',
      Uri.parse(url),
      headers: <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode(payload),
    );
  }

  Future<_HttpResponse> _postForm(Uri uri, Map<String, String> data) {
    return _send(
      'POST',
      uri,
      headers: <String, String>{
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json',
      },
      body: Uri(queryParameters: data).query,
    );
  }

  Future<_HttpResponse> _send(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    String? body,
  }) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final HttpClientRequest request = await client.openUrl(method, uri);
      headers?.forEach((String key, String value) {
        request.headers.set(key, value);
      });
      if (body != null) request.write(body);
      final HttpClientResponse response = await request.close();
      final String text = await response.transform(utf8.decoder).join();
      return _HttpResponse(response.statusCode, text);
    } on SocketException catch (e) {
      throw MsLoginException('网络错误，无法获取令牌：${e.message}');
    } finally {
      client.close(force: true);
    }
  }

  static Map<String, dynamic> _decodeMap(String body) {
    try {
      final Object? value = jsonDecode(body);
      if (value is Map<String, dynamic>) return value;
    } catch (_) {
      // 落到统一错误
    }
    throw const MsLoginException('授权失败：微软返回数据异常');
  }

  static String _displayClaim(Map<String, dynamic> data, String key) {
    final Object? claims = data['DisplayClaims'];
    if (claims is Map) {
      final Object? xui = claims['xui'];
      if (xui is List && xui.isNotEmpty && xui.first is Map) {
        return (xui.first as Map<dynamic, dynamic>)[key] as String? ?? '';
      }
    }
    return '';
  }

  static String _xstsError(String body) {
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final int? code = int.tryParse('${decoded['XErr']}');
        switch (code) {
          case 2148916233:
            return '该账号没有 Xbox 账户，请先在 xbox.com 创建';
          case 2148916235:
            return '该账号所在区域不支持 Xbox Live';
          case 2148916238:
            return '该账号是未成年人，需要家长同意后重试';
          default:
            return 'Xbox 授权失败（错误码 ${decoded['XErr']}）';
        }
      }
    } catch (_) {
      // 忽略解析失败
    }
    return 'Xbox 授权失败';
  }

  static String _errorCode(String body) {
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return '${decoded['error'] ?? ''}';
    } catch (_) {
      // 忽略
    }
    return '';
  }

  static String _errorDetail(String body) {
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final Object? detail = decoded['error_description'] ?? decoded['error'];
        if (detail != null && '$detail'.isNotEmpty) return '$detail';
      }
    } catch (_) {
      // 忽略
    }
    return '微软返回数据异常';
  }

  static String _formatUuid(String id) {
    if (id.contains('-')) return id;
    if (id.length != 32) return id;
    return '${id.substring(0, 8)}-${id.substring(8, 12)}-'
        '${id.substring(12, 16)}-${id.substring(16, 20)}-${id.substring(20)}';
  }

  static String _randomUrlSafe(int byteCount) {
    final Random random = Random.secure();
    final List<int> bytes =
        List<int>.generate(byteCount, (_) => random.nextInt(256));
    return _base64Url(bytes);
  }

  static String _base64Url(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');
}

class _HttpResponse {
  const _HttpResponse(this.statusCode, this.body);

  final int statusCode;
  final String body;
}

// 与 Python 端 _SUCCESS_HTML / _FAIL_HTML / _WAIT_HTML 文案一致。
const String _successHtml = '''<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8"><title>授权完成</title></head>
<body style="font-family:system-ui;text-align:center;padding-top:80px;color:#1F3B38">
<h2>授权完成</h2><p>可以关闭此页面并返回启动器。</p></body></html>''';

const String _failHtml = '''<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8"><title>授权失败</title></head>
<body style="font-family:system-ui;text-align:center;padding-top:80px;color:#1F3B38">
<h2>授权失败</h2><p>请回到启动器重试。</p></body></html>''';

const String _waitHtml = '''<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8"><title>等待授权</title></head>
<body style="font-family:system-ui;text-align:center;padding-top:80px;color:#1F3B38">
<h2>等待授权</h2><p>请稍候…</p></body></html>''';
