import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../platform/platform_paths.dart';
import '../storage/app_config.dart';
import 'ms_oauth.dart';

/// 对应 backend/account_manager.py：
/// 离线模式玩家名 + 稳定 UUID；微软登录交给 MsLoginSession；
/// 头像下载到本地缓存后再通知 UI 读取。
class AccountManager extends ChangeNotifier {
  AccountManager() {
    _load();
    unawaited(_refreshAvatar());
  }

  static final RegExp _namePattern = RegExp(r'^[A-Za-z0-9_]{1,16}$');

  String _type = 'offline';
  String _name = 'ACLPlayer';
  String _msUuid = '';
  String _msToken = '';
  String _msRefresh = '';
  String _msStatus = '';
  String _msError = '';

  // ── 第三方皮肤站（Yggdrasil / authlib-injector）──
  String _yggRoot = ''; // 皮肤站 Yggdrasil API 根地址
  String _yggUuid = '';
  String _yggToken = '';

  Uint8List? _avatarBytes;
  bool _avatarFetching = false;

  /// 账号完整皮肤（64x64/64x32 原图），登录成功后自动下载。
  Uint8List? _skinBytes;
  bool _skinFetching = false;

  MsLoginSession? _session;

  /// 后台错误（如免密刷新失败）且登录弹窗未打开时，由外层弹底部提示。
  void Function(String message)? onErrorToast;

  // ── 只读状态 ────────────────────────────────

  String get accountType => _type;

  String get playerName => _name;

  String get playerUuid {
    if (_type == 'ms' && _msUuid.isNotEmpty) return _msUuid;
    if (_type == 'yggdrasil' && _yggUuid.isNotEmpty) return _yggUuid;
    return offlineUuid(_name);
  }

  String get accessToken {
    if (_type == 'ms') return _msToken;
    if (_type == 'yggdrasil' && _yggToken.isNotEmpty) return _yggToken;
    return 'token:$playerUuid';
  }

  /// 当前账号是否为第三方皮肤站账号。
  bool get isYggdrasil => _type == 'yggdrasil';

  /// 皮肤站 Yggdrasil API 根地址（仅第三方账号非空）。
  String get yggRoot => _yggRoot;

  /// 本地头像缓存内容（可能为空，UI 用默认 Steve 兜底）。
  /// 直接放在内存里，避免文件同名时 Flutter 图片缓存不刷新。
  Uint8List? get avatarBytes => _avatarBytes;

  /// 账号完整皮肤（可能为空，皮肤页用默认/已上传皮肤兜底）。
  Uint8List? get skinBytes => _skinBytes;

  String get msStatus => _msStatus;

  String get msError => _msError;

  bool get loggingIn => _session != null;

  // ── 初始化 / 持久化 ─────────────────────────

  void _load() {
    final Map<String, dynamic> acc = AppConfig.instance.account();
    _type = (acc['type'] as String?)?.trim().isNotEmpty == true
        ? acc['type'] as String
        : 'offline';
    final String name = (acc['name'] as String?)?.trim() ?? '';
    _name = name.isNotEmpty ? name : 'ACLPlayer';
    _msUuid = (acc['uuid'] as String?) ?? '';
    _msToken = (acc['token'] as String?) ?? '';
    _msRefresh = (acc['refresh'] as String?) ?? '';
    _yggRoot = (acc['yggRoot'] as String?) ?? '';
    _yggUuid = (acc['yggUuid'] as String?) ?? '';
    _yggToken = (acc['yggToken'] as String?) ?? '';
  }

  void _persistAccount() {
    AppConfig.instance.saveAccount(<String, dynamic>{
      'type': _type,
      'name': _name,
      'uuid': _msUuid,
      'refresh': _msRefresh,
      'token': _msToken,
      'yggRoot': _yggRoot,
      'yggUuid': _yggUuid,
      'yggToken': _yggToken,
    });
  }

  // ── 离线模式 ────────────────────────────────

  bool setPlayerName(String name) {
    final String value = name.trim();
    if (!_namePattern.hasMatch(value)) {
      _setMsError('玩家名只能使用字母、数字、下划线，长度 1~16');
      return false;
    }
    _type = 'offline';
    _name = value;
    _setMsError('');
    _persistAccount();
    unawaited(_refreshAvatar());
    notifyListeners();
    return true;
  }

  // ── 微软登录 ────────────────────────────────

  Future<void> startMsLogin() async {
    if (_session != null) return;
    _setMsError('');
    _msStatus = '正在打开微软登录页面…';
    notifyListeners();

    final MsLoginSession session = MsLoginSession(
      onStatus: (String status) {
        _msStatus = status;
        notifyListeners();
      },
    );
    _session = session;
    try {
      final MsAccountInfo info = await session.login();
      _applyAccount(info);
    } on MsLoginException catch (e) {
      _setMsError(e.message);
    } catch (e) {
      _setMsError('微软登录失败：$e');
    } finally {
      _session = null;
      _msStatus = '';
      notifyListeners();
    }
  }

  void cancelMsLogin() {
    _session?.cancel();
    _msStatus = '';
    notifyListeners();
  }

  void logoutMs() {
    _type = 'offline';
    _msToken = '';
    _msUuid = '';
    _msRefresh = '';
    _msStatus = '';
    _yggRoot = '';
    _yggUuid = '';
    _yggToken = '';
    _setMsError('');
    _persistAccount();
    unawaited(_refreshAvatar());
    notifyListeners();
  }

  // ── 第三方皮肤站登录（Yggdrasil authenticate）──

  /// 账号密码登录皮肤站；root 形如 https://littleskin.cn/api/yggdrasil
  Future<void> loginYggdrasil(
    String root,
    String username,
    String password,
  ) async {
    final String cleanRoot = root.trim().replaceAll(RegExp(r'/+$'), '');
    _setMsError('');
    _msStatus = '正在登录皮肤站…';
    notifyListeners();
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final HttpClientRequest req = await client.postUrl(
        Uri.parse('$cleanRoot/authserver/authenticate'),
      );
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(<String, dynamic>{
        'agent': <String, dynamic>{'name': 'MinecraftLauncher', 'version': 1},
        'username': username,
        'password': password,
        'clientToken': 'aurora-craft-launcher',
        'requestUser': false,
      }));
      final HttpClientResponse resp = await req.close();
      final String body = await utf8.decoder.bind(resp).join();
      if (resp.statusCode != 200) {
        // Yggdrasil 规范：失败返回 errorMessage
        String msg = '登录失败（HTTP ${resp.statusCode}）';
        try {
          final Object? decoded = jsonDecode(body);
          if (decoded is Map && decoded['errorMessage'] is String) {
            msg = decoded['errorMessage'] as String;
          }
        } catch (_) {}
        _setMsError(msg);
        return;
      }
      final Object? decoded = jsonDecode(body);
      if (decoded is! Map) {
        _setMsError('皮肤站返回格式异常');
        return;
      }
      final String token = (decoded['accessToken'] ?? '').toString();
      Object? profile = decoded['selectedProfile'];
      if (profile is! Map) {
        final Object? list = decoded['availableProfiles'];
        if (list is List && list.isNotEmpty && list.first is Map) {
          profile = list.first;
        }
      }
      if (token.isEmpty || profile is! Map) {
        _setMsError('该账号在皮肤站没有可用的角色档案');
        return;
      }
      _type = 'yggdrasil';
      _name = (profile['name'] ?? '').toString();
      _yggUuid = (profile['id'] ?? '').toString();
      _yggToken = token;
      _yggRoot = cleanRoot;
      _msStatus = '';
      _setMsError('');
      _persistAccount();
      unawaited(_refreshAvatar());
      notifyListeners();
    } catch (e) {
      _setMsError('皮肤站登录失败：$e');
    } finally {
      client.close(force: true);
      _msStatus = '';
      notifyListeners();
    }
  }

  /// 从皮肤站拉取当前账号的皮肤贴图地址（yggdrasil sessionserver）。
  Future<String?> _yggSkinUrl() async {
    if (_type != 'yggdrasil' || _yggUuid.isEmpty || _yggRoot.isEmpty) {
      return null;
    }
    final String uuid = _yggUuid.replaceAll('-', '');
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final HttpClientRequest req = await client.getUrl(
        Uri.parse(
            '$_yggRoot/sessionserver/session/minecraft/profile/$uuid'),
      );
      req.headers.set('Accept', 'application/json');
      final HttpClientResponse resp = await req.close();
      if (resp.statusCode != 200) return null;
      final String body = await utf8.decoder.bind(resp).join();
      final Object? decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final Object? props = decoded['properties'];
      String? textureValue;
      if (props is List) {
        for (final Object? p in props) {
          if (p is Map && p['name'] == 'textures') {
            textureValue = (p['value'] ?? '').toString();
            break;
          }
        }
      }
      if (textureValue == null || textureValue.isEmpty) return null;
      final Object? tex = jsonDecode(utf8.decode(base64Decode(textureValue)));
      final Object? textures = tex is Map ? tex['textures'] : null;
      final Object? skin = textures is Map ? textures['SKIN'] : null;
      final String url = skin is Map ? (skin['url'] ?? '').toString() : '';
      return url.isEmpty ? null : url;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 启动时用保存的 refresh_token 静默刷新；失败清空令牌并提示重新授权。
  Future<void> refreshMsToken() async {
    if (_type != 'ms' || _msRefresh.isEmpty || _session != null) return;
    final MsLoginSession session = MsLoginSession();
    _session = session;
    try {
      final MsAccountInfo info = await session.refresh(_msRefresh);
      _applyAccount(info);
    } on MsLoginException {
      _clearExpired();
    } catch (_) {
      _clearExpired();
    } finally {
      _session = null;
      notifyListeners();
    }
  }

  void _applyAccount(MsAccountInfo info) {
    _type = 'ms';
    _name = info.name;
    _msUuid = info.uuid;
    _msToken = info.accessToken;
    if (info.refreshToken.isNotEmpty) _msRefresh = info.refreshToken;
    _msStatus = '';
    _setMsError('');
    _persistAccount();
    unawaited(_refreshAvatar());
    notifyListeners();
  }

  void _clearExpired() {
    _type = 'offline';
    _msToken = '';
    _msUuid = '';
    _msRefresh = '';
    _msStatus = '';
    _persistAccount();
    _setMsError('登录已过期，请重新授权');
    onErrorToast?.call('登录已过期，请重新授权');
    unawaited(_refreshAvatar());
  }

  void _setMsError(String value) {
    if (_msError == value) return;
    _msError = value;
    notifyListeners();
  }

  // ── 头像缓存 ────────────────────────────────

  File _avatarDest() {
    final String key = (_type == 'ms' && _msUuid.isNotEmpty)
        ? _msUuid.replaceAll('-', '')
        : _name;
    final String safe = key.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '');
    final String fileName = safe.isEmpty
        ? 'player'
        : (safe.length > 40 ? safe.substring(0, 40) : safe);
    return File('${PlatformPaths.avatarDir.path}/$fileName.png');
  }

  /// 头像源按可用性排序：mc-heads → minotar（国内可用）→ crafatar。
  List<String> _avatarUrls() {
    final String name = _name.isEmpty ? 'Steve' : _name;
    final List<String> urls = <String>[];
    if (_type == 'yggdrasil') {
      // 皮肤站账号：头像由完整皮肤裁剪（见 _refreshAvatar），不再走在线源
      return urls;
    }
    if (_type == 'ms' && _msUuid.isNotEmpty) {
      urls.add('https://mc-heads.net/avatar/${_msUuid.replaceAll('-', '')}/64');
    } else {
      urls.add('https://mc-heads.net/avatar/$name/64');
    }
    urls.add('https://minotar.net/helm/$name/64.png');
    if (_type == 'ms' && _msUuid.isNotEmpty) {
      urls.add('https://crafatar.com/avatars/$_msUuid?overlay&size=64');
    }
    return urls;
  }

  Future<void> _refreshAvatar() async {
    unawaited(_refreshSkin());
    if (_avatarFetching) return;
    final File dest = _avatarDest();
    if (dest.existsSync()) {
      try {
        _avatarBytes = dest.readAsBytesSync();
        notifyListeners();
      } catch (_) {
        _avatarBytes = null;
      }
    }
    // 皮肤站账号：从完整皮肤裁剪头像（含帽子层）
    if (_type == 'yggdrasil') {
      final String? skinUrl = await _yggSkinUrl();
      if (skinUrl != null) {
        final List<int>? skin = await _download(skinUrl);
        if (skin != null && skin.isNotEmpty) {
          final Uint8List? head = await _cropHeadPng(skin);
          if (head != null) {
            try {
              await dest.parent.create(recursive: true);
              await dest.writeAsBytes(head, flush: true);
              _avatarBytes = head;
              notifyListeners();
            } catch (_) {}
          }
        }
      }
      return;
    }
    _avatarFetching = true;
    try {
      for (final String url in _avatarUrls()) {
        final List<int>? bytes = await _download(url);
        if (bytes == null || bytes.isEmpty) continue;
        try {
          await dest.parent.create(recursive: true);
          await dest.writeAsBytes(bytes);
          _avatarBytes = Uint8List.fromList(bytes);
          notifyListeners();
          return;
        } catch (_) {
          // 写缓存失败就继续试下一个源
        }
      }
    } finally {
      _avatarFetching = false;
    }
  }

  /// 皮肤缓存文件（与头像同目录，按账号区分文件名）。
  File _skinDest() {
    final String key = (_type == 'ms' && _msUuid.isNotEmpty)
        ? _msUuid.replaceAll('-', '')
        : _name;
    final String safe = key.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '');
    final String fileName = safe.isEmpty
        ? 'player_skin'
        : ('${safe.length > 36 ? safe.substring(0, 36) : safe}_skin');
    return File('${PlatformPaths.avatarDir.path}/$fileName.png');
  }

  /// 皮肤源按可用性排序：mc-heads → minotar（国内可用）→ crafatar。
  List<String> _skinUrls() {
    final String name = _name.isEmpty ? 'Steve' : _name;
    final List<String> urls = <String>[];
    if (_type == 'ms' && _msUuid.isNotEmpty) {
      urls.add('https://mc-heads.net/skin/${_msUuid.replaceAll('-', '')}');
    }
    urls.add('https://mc-heads.net/skin/$name');
    urls.add('https://minotar.net/skin/$name');
    if (_type == 'ms' && _msUuid.isNotEmpty) {
      urls.add('https://crafatar.com/skins/$_msUuid');
    }
    return urls;
  }

  /// 登录后自动拉取账号完整皮肤，切换账号/改名后重新下载。
  Future<void> _refreshSkin() async {
    if (_skinFetching) return;
    final File dest = _skinDest();
    if (dest.existsSync()) {
      try {
        _skinBytes = dest.readAsBytesSync();
        notifyListeners();
      } catch (_) {
        _skinBytes = null;
      }
    }
    _skinFetching = true;
    try {
      // 皮肤站账号：直接从 sessionserver 纹理下载完整皮肤
      if (_type == 'yggdrasil') {
        final String? skinUrl = await _yggSkinUrl();
        if (skinUrl != null) {
          final List<int>? bytes = await _download(skinUrl);
          if (bytes != null && bytes.isNotEmpty) {
            try {
              await dest.parent.create(recursive: true);
              await dest.writeAsBytes(bytes, flush: true);
              _skinBytes = Uint8List.fromList(bytes);
              notifyListeners();
            } catch (_) {}
          }
        }
        return;
      }
      for (final String url in _skinUrls()) {
        final List<int>? bytes = await _download(url);
        if (bytes == null || bytes.isEmpty) continue;
        try {
          await dest.parent.create(recursive: true);
          await dest.writeAsBytes(bytes);
          _skinBytes = Uint8List.fromList(bytes);
          notifyListeners();
          return;
        } catch (_) {
          // 写缓存失败就继续试下一个源
        }
      }
    } finally {
      _skinFetching = false;
    }
  }

  Future<List<int>?> _download(String url) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final HttpClientRequest request = await client.getUrl(Uri.parse(url));
      final HttpClientResponse response = await request.close();
      if (response.statusCode != 200) return null;
      return await response.fold<List<int>>(
        <int>[],
        (List<int> previous, List<int> chunk) => previous..addAll(chunk),
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 从完整皮肤贴图裁剪 64×64 头像（头部 8×8 + 帽子层 40×8 叠加）。
  Future<Uint8List?> _cropHeadPng(List<int> skinBytes) async {
    try {
      final ui.Codec codec = await ui.instantiateImageCodec(
        Uint8List.fromList(skinBytes),
      );
      final ui.FrameInfo frame = await codec.getNextFrame();
      final ui.Image image = frame.image;
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final ui.Canvas canvas = ui.Canvas(recorder);
      final ui.Paint paint = ui.Paint()..filterQuality = ui.FilterQuality.none;
      const ui.Rect head = ui.Rect.fromLTWH(8, 8, 8, 8);
      const ui.Rect dst = ui.Rect.fromLTWH(0, 0, 64, 64);
      canvas.drawImageRect(image, head, dst, paint);
      canvas.drawImageRect(
        image,
        const ui.Rect.fromLTWH(40, 8, 8, 8),
        dst,
        paint,
      );
      final ui.Picture picture = recorder.endRecording();
      final ui.Image out = await picture.toImage(64, 64);
      final ByteData? data =
          await out.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      out.dispose();
      picture.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// 复刻 Java UUID.nameUUIDFromBytes("OfflinePlayer:"+name)。
  static String offlineUuid(String playerName) {
    final Uint8List digest = Uint8List.fromList(
      md5.convert(utf8.encode('OfflinePlayer:$playerName')).bytes,
    );
    digest[6] = (digest[6] & 0x0F) | 0x30;
    digest[8] = (digest[8] & 0x3F) | 0x80;
    final String hex =
        digest.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
