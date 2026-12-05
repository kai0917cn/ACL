import '../network/downloader.dart';

/// 版本清单里的一条记录（id / 版本 JSON 地址 / 类型）。
class VersionEntry {
  const VersionEntry({
    required this.id,
    required this.url,
    required this.type,
  });

  final String id;
  final String url;
  final String type;
}

/// 逐行翻译 backend/version_manager.py 的清单部分：
/// 拉取 Mojang version_manifest_v2，并按 Tab 过滤 release / snapshot / old。
class VersionManifest {
  VersionManifest._();

  static const String manifestUrl =
      'https://piston-meta.mojang.com/mc/game/version_manifest_v2.json';

  /// 版本分类 Tab：QML 传入的 key → manifest 里 type 字段的取值集合。
  static const Map<String, List<String>> typeGroups = <String, List<String>>{
    'release': <String>['release'],
    'snapshot': <String>['snapshot'],
    'old': <String>['old_beta', 'old_alpha'],
  };

  /// 拉取完整清单（保持 manifest 原顺序，新版本在前）。
  static Future<List<VersionEntry>> fetch(Downloader downloader) async {
    final Map<String, dynamic> data = await downloader.fetchJson(
      manifestUrl,
      timeout: const Duration(seconds: 15),
    );
    final Object? rawVersions = data['versions'];
    final List<VersionEntry> entries = <VersionEntry>[];
    if (rawVersions is List) {
      for (final Object? item in rawVersions) {
        if (item is! Map) continue;
        final Object? id = item['id'];
        final Object? url = item['url'];
        if (id is! String || url is! String) continue;
        entries.add(
          VersionEntry(
            id: id,
            url: url,
            type: item['type'] is String ? item['type'] as String : 'release',
          ),
        );
      }
    }
    return entries;
  }

  static List<String> idsForCategory(
    List<VersionEntry> entries,
    String category,
  ) {
    final List<String> types = typeGroups[category] ?? typeGroups['release']!;
    return <String>[
      for (final VersionEntry entry in entries)
        if (types.contains(entry.type)) entry.id,
    ];
  }
}
