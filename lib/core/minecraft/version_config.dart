import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

/// 逐行翻译 backend/version_config.py：
/// 版本专属配置存于 `versions/{id}/ACL.config.json`，随版本目录走，切游戏目录不丢。
class VersionConfig {
  VersionConfig._();

  static const String fileName = 'ACL.config.json';

  /// 默认值（name 空 = 用版本 id，category 默认原版）。
  static const Map<String, dynamic> defaults = <String, dynamic>{
    'name': '',
    'icon': '',
    'category': '原版',
    'javaPath': '',
    'maxMemoryMb': 0,
    'minMemoryMb': 0,
    'jvmArgs': '',
    'gameArgs': '',
    'isolated': false,
  };

  static const List<String> _intKeys = <String>[
    'maxMemoryMb',
    'minMemoryMb',
  ];

  static const List<String> _strKeys = <String>[
    'name',
    'icon',
    'category',
    'javaPath',
    'jvmArgs',
    'gameArgs',
  ];

  /// 优先 ACL.config.json，兼容旧版 KAL.config.json。
  static File configPath(Directory mcDir, String versionId) {
    final File path = File(
      '${mcDir.path}${Platform.pathSeparator}versions'
      '${Platform.pathSeparator}$versionId'
      '${Platform.pathSeparator}$fileName',
    );
    if (!path.existsSync()) {
      final File legacy = File(
        '${path.parent.path}${Platform.pathSeparator}KAL.config.json',
      );
      if (legacy.existsSync()) return legacy;
    }
    return path;
  }

  static Map<String, dynamic> load(Directory mcDir, String versionId) {
    final Map<String, dynamic> cfg = Map<String, dynamic>.from(defaults);
    if (versionId.isEmpty) return cfg;
    try {
      final Object? raw = jsonDecode(
        configPath(mcDir, versionId).readAsStringSync(),
      );
      if (raw is! Map) return cfg;
      for (final String key in _strKeys) {
        final Object? value = raw[key];
        if (value is String) cfg[key] = value;
      }
      for (final String key in _intKeys) {
        final Object? value = raw[key];
        final int? parsed = value is num
            ? value.toInt()
            : int.tryParse(value?.toString() ?? '');
        if (parsed != null) cfg[key] = math.max(0, parsed);
      }
      cfg['isolated'] = raw['isolated'] == true;
    } catch (_) {
      // 文件缺失 / 损坏时返回默认配置，与 Python 端一致
    }
    return cfg;
  }

  static void save(
    Directory mcDir,
    String versionId,
    Map<String, dynamic> values,
  ) {
    if (versionId.isEmpty) return;
    final Map<String, dynamic> cfg = load(mcDir, versionId);

    for (final String key in _strKeys) {
      if (values.containsKey(key) && values[key] is String) {
        cfg[key] = (values[key] as String).trim();
      }
    }
    for (final String key in _intKeys) {
      if (values.containsKey(key)) {
        final Object? value = values[key];
        final int? parsed = value is num
            ? value.toInt()
            : int.tryParse(value?.toString() ?? '');
        if (parsed != null) cfg[key] = math.max(0, parsed);
      }
    }
    if (values.containsKey('isolated')) {
      cfg['isolated'] = values['isolated'] == true;
    }

    final File path = configPath(mcDir, versionId);
    path.parent.createSync(recursive: true);
    path.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(cfg),
    );
  }

  /// 把 1.20.2 / 1.20 / 24w14a 之类排成新版本在前（数字段倒序）。
  /// 与 Python 的 `([-n for n in numbers], version_id)` 完全一致：
  /// 数字段逐项取反后升序，前缀相同时较短的版本排在前面。
  static int compareVersionDesc(String a, String b) {
    final List<int> left = _numbers(a);
    final List<int> right = _numbers(b);
    final int common = math.min(left.length, right.length);
    for (int i = 0; i < common; i++) {
      final int cmp = right[i].compareTo(left[i]); // 倒序
      if (cmp != 0) return cmp;
    }
    if (left.length != right.length) {
      return left.length.compareTo(right.length);
    }
    return a.compareTo(b);
  }

  static List<int> _numbers(String value) {
    final List<int> numbers = <int>[];
    for (final RegExpMatch match in RegExp(r'\d+').allMatches(value)) {
      final int? parsed = int.tryParse(match.group(0)!);
      if (parsed != null) numbers.add(parsed);
    }
    return numbers;
  }
}
