import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../platform/platform_paths.dart';

/// 字体变更总线：字号 getter 变化后触发各层刷新。
/// 定律：改任何设置【不许关闭窗口】——全部即时生效，禁止重启流程。
class FontBus {
  FontBus._();
  static final List<void Function()> _listeners = <void Function()>[];
  static void add(void Function() f) => _listeners.add(f);
  static void remove(void Function() f) => _listeners.remove(f);
  static void fire() {
    for (final void Function() f in List<void Function()>.of(_listeners)) {
      f();
    }
  }
}

/// 对应 backend/app_config.py 的 config.json 读写（当前只接账号部分）。
///
/// 保留文件里已有的主题字段（accent / bgColor / bgImage / maskOpacity），
/// 避免后续 M1 迁移时互相覆盖。
class AppConfig {
  AppConfig._();

  static final AppConfig instance = AppConfig._();

  Map<String, dynamic>? _data;

  Map<String, dynamic> _load() {
    final Map<String, dynamic>? cached = _data;
    if (cached != null) return cached;

    Map<String, dynamic> data = <String, dynamic>{};
    try {
      final File file = PlatformPaths.configFile;
      if (file.existsSync()) {
        final Object? parsed = jsonDecode(file.readAsStringSync());
        if (parsed is Map<String, dynamic>) data = parsed;
      }
    } catch (_) {
      // 文件损坏时按空配置处理，与 Python 端一致
      data = <String, dynamic>{};
    }
    return _data = data;
  }

  void _save() {
    try {
      PlatformPaths.configDir.createSync(recursive: true);
      PlatformPaths.configFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(_load()),
      );
    } catch (_) {
      // 写盘失败不影响运行
    }
  }

  /// 微软/离线账号：type/name/uuid/refresh/token。
  Map<String, dynamic> account() {
    final Object? acc = _load()['account'];
    return acc is Map<String, dynamic>
        ? Map<String, dynamic>.from(acc)
        : <String, dynamic>{};
  }

  void saveAccount(Map<String, dynamic> data) {
    _load()['account'] = Map<String, dynamic>.from(data);
    _save();
  }

  void clearAccount() {
    _load().remove('account');
    _save();
  }

  /// 收藏的版本 id（对应旧版 QSettings 的 favorites）。
  List<String> favorites() {
    final Object? raw = _load()['favorites'];
    if (raw is List) {
      return <String>[
        for (final Object? item in raw)
          if (item is String && item.isNotEmpty) item,
      ];
    }
    return <String>[];
  }

  void saveFavorites(List<String> values) {
    _load()['favorites'] = List<String>.from(values);
    _save();
  }

  /// 上次选中的版本 id（对应旧版 QSettings 的 lastVersion）。
  String get lastVersion {
    final Object? value = _load()['lastVersion'];
    return value is String ? value : '';
  }

  void saveLastVersion(String id) {
    _load()['lastVersion'] = id;
    _save();
  }

  // ── 全局启动默认值（版本未单独配置时回退使用） ──
  static const Map<String, dynamic> _defaultLaunch = <String, dynamic>{
    'javaPath': '',
    'maxMemoryMb': 0,
    'minMemoryMb': 0,
    'jvmArgs': '',
    'gameArgs': '',
  };

  Map<String, dynamic> launchDefaults() {
    final Map<String, dynamic> def = Map<String, dynamic>.from(_defaultLaunch);
    final Object? raw = _load()['launchDefaults'];
    if (raw is Map) {
      for (final String key in def.keys) {
        final Object? v = raw[key];
        if (key == 'maxMemoryMb' || key == 'minMemoryMb') {
          final int? parsed = v is num ? v.toInt() : int.tryParse('$v');
          if (parsed != null) def[key] = parsed < 0 ? 0 : parsed;
        } else if (v is String) {
          def[key] = v;
        }
      }
    }
    return def;
  }

  void saveLaunchDefaults(Map<String, dynamic> values) {
    final Map<String, dynamic> cur = launchDefaults();
    for (final String key in cur.keys) {
      if (!values.containsKey(key)) continue;
      if (key == 'maxMemoryMb' || key == 'minMemoryMb') {
        final Object? v = values[key];
        final int? parsed = v is num ? v.toInt() : int.tryParse('$v');
        cur[key] = parsed == null || parsed < 0 ? 0 : parsed;
      } else {
        cur[key] = '${values[key]}';
      }
    }
    _load()['launchDefaults'] = cur;
    _save();
  }

  /// 用户选择的游戏根目录（空字符串 = 使用默认目录）。
  String get gameDirPath {
    final Object? v = _load()['gameDir'];
    return v is String ? v : '';
  }

  void saveGameDir(String path) {
    _load()['gameDir'] = path;
    _save();
  }

  /// 当前主题主色（未设置时回退默认色）。
  Color get accent {
    final Object? v = _load()['accent'];
    return v is int ? Color(v) : AppColors.defaultAccent;
  }

  void saveAccent(Color color) {
    _load()['accent'] = color.value;
    _save();
  }

  // ── 个性化：背景色 / 背景图 / 遮罩 ──
  /// 自定义背景色（十六进制字符串，空 = 跟随主色）。
  String get backgroundColor {
    final Object? v = _load()['bgColor'];
    return v is String ? v : '';
  }

  void saveBackgroundColor(String hex) {
    _load()['bgColor'] = hex;
    _save();
  }

  /// 背景图本地路径（文件不存在时返回空串）。
  String get bgImage {
    final Object? v = _load()['bgImage'];
    if (v is! String || v.isEmpty) return '';
    return File(v).existsSync() ? v : '';
  }

  void saveBgImage(String path) {
    _load()['bgImage'] = path;
    _save();
  }

  /// 背景遮罩浓度 0.0~0.9（默认 0.5）。
  double get maskOpacity {
    final Object? v = _load()['maskOpacity'];
    final double d = v is num ? v.toDouble() : 0.5;
    return d.clamp(0.0, 0.9);
  }

  void saveMaskOpacity(double value) {
    _load()['maskOpacity'] = value.clamp(0.0, 0.9);
    _save();
  }

  // ── 个性化：字体（大小缩放 / 粗细档位）──
  /// 全局字体缩放 0.8~1.4（默认 1.0）。
  double get fontScale {
    final Object? v = _load()['fontScale'];
    final double d = v is num ? v.toDouble() : 1.0;
    return d.clamp(0.8, 1.4);
  }

  void saveFontScale(double value) {
    _load()['fontScale'] = value.clamp(0.8, 1.4);
    _save();
  }

  /// 字体粗细档位 0~4：细/正常/中/粗/特粗（默认 1 = 正常）。
  static const List<FontWeight> fontWeights = <FontWeight>[
    FontWeight.w300,
    FontWeight.w400,
    FontWeight.w500,
    FontWeight.w700,
    FontWeight.w800,
  ];
  static const List<String> fontWeightLabels = <String>[
    '细',
    '正常',
    '中',
    '粗',
    '特粗',
  ];

  int get fontWeightLevel {
    final Object? v = _load()['fontWeightLevel'];
    final int i = v is int ? v : 1;
    return i.clamp(0, fontWeights.length - 1);
  }

  void saveFontWeightLevel(int level) {
    _load()['fontWeightLevel'] = level.clamp(0, fontWeights.length - 1);
    _save();
  }
}
