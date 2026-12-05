import 'dart:convert';

import '../network/downloader.dart';

/// Modrinth 搜索结果的一条记录（对应 backend/modrinth.py 的 _Project）。
class ModrinthProject {
  const ModrinthProject({
    required this.id,
    required this.slug,
    required this.title,
    required this.description,
    required this.iconUrl,
    required this.author,
    required this.downloads,
    required this.versions,
    required this.categories,
  });

  final String id;
  final String slug;
  final String title;
  final String description;
  final String? iconUrl;
  final String author;
  final int downloads;

  /// 兼容的游戏版本列表（用于显示「适配版本」）。
  final List<String> versions;

  /// 展示用分类（mod / modpack / resourcepack / shader 等）。
  final List<String> categories;

  factory ModrinthProject.fromJson(Map<String, dynamic> json) {
    final Object? rawVersions = json['versions'];
    final List<String> versions = rawVersions is List
        ? rawVersions.whereType<String>().toList()
        : <String>[];
    final Object? rawCats = json['display_categories'];
    final List<String> categories =
        rawCats is List ? rawCats.whereType<String>().toList() : <String>[];
    return ModrinthProject(
      id: (json['project_id'] as String?) ?? '',
      slug: (json['slug'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      iconUrl: json['icon_url'] as String?,
      author: (json['author'] as String?) ?? '',
      downloads: (json['downloads'] as num?)?.toInt() ?? 0,
      versions: versions,
      categories: categories,
    );
  }
}

/// 一个可下载的文件（对应 modrinth.py 的 _File）。
class ModrinthFile {
  const ModrinthFile({required this.url, required this.filename});

  final String url;
  final String filename;
}

/// 项目的一个发布版本（对应 /project/{id}/version 的一条记录）。
class ModrinthVersion {
  const ModrinthVersion({
    required this.name,
    required this.gameVersions,
    required this.loaders,
    required this.url,
    required this.filename,
    required this.date,
    required this.size,
  });

  final String name;
  final List<String> gameVersions;
  final List<String> loaders;
  final String url;
  final String filename;
  final DateTime date;
  final int size; // 字节
}

/// 与 Modrinth 交互：搜索项目、解析某个项目在指定版本/加载器下的下载地址。
///
/// 对齐 backend/modrinth.py，镜像走直连（Modrinth CDN 全球可达，无需 BMCLAPI）。
class ModrinthRepository {
  ModrinthRepository(this._downloader);

  final Downloader _downloader;

  static const String _base = 'https://api.modrinth.com/v2';
  static const Map<String, String> _headers = <String, String>{
    'User-Agent': 'AuroraCraftLauncherPlus/0.1 (contact via github)',
    'Accept': 'application/json',
  };

  /// 搜索项目。[type] 为 mod / modpack / resourcepack / shaders，
  /// [gameVersion] 非空时按游戏版本过滤（对应 facets = [["project_type:type"],["versions:x"]]）。
  Future<List<ModrinthProject>> search({
    required String query,
    required String type,
    String? gameVersion,
    int limit = 20,
  }) async {
    final List<List<String>> facets = <List<String>>[
      <String>['project_type:$type'],
    ];
    if (gameVersion != null && gameVersion.isNotEmpty) {
      facets.add(<String>['versions:$gameVersion']);
    }
    final String encodedQuery = Uri.encodeComponent(query);
    final String encodedFacets = Uri.encodeComponent(jsonEncode(facets));
    final String url = '$_base/search?'
        'query=$encodedQuery&limit=$limit&facets=$encodedFacets&index=relevance';
    final Object? decoded =
        await _downloader.fetchJsonValue(url, headers: _headers);
    if (decoded is! Map) return <ModrinthProject>[];
    final Object? hits = decoded['hits'];
    if (hits is! List) return <ModrinthProject>[];
    return hits
        .whereType<Map>()
        .map((Map e) => ModrinthProject.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// 拉取项目的全部发布版本（新→旧），供版本选择窗口展示。
  Future<List<ModrinthVersion>> listVersions(String projectId) async {
    final String url = '$_base/project/$projectId/version';
    final Object? decoded =
        await _downloader.fetchJsonValue(url, headers: _headers);
    if (decoded is! List) return <ModrinthVersion>[];
    final List<ModrinthVersion> out = <ModrinthVersion>[];
    for (final Object? raw in decoded) {
      if (raw is! Map) continue;
      final Map<String, dynamic> m = Map<String, dynamic>.from(raw);
      final Object? filesRaw = m['files'];
      if (filesRaw is! List || filesRaw.isEmpty) continue;
      Map<String, dynamic>? file;
      for (final Object? f in filesRaw) {
        if (f is Map && f['primary'] == true) {
          file = Map<String, dynamic>.from(f);
          break;
        }
      }
      file ??= Map<String, dynamic>.from(filesRaw.first as Map);
      final String? urlValue = file['url'] as String?;
      final String? filename = file['filename'] as String?;
      if (urlValue == null || urlValue.isEmpty || filename == null) continue;
      out.add(ModrinthVersion(
        name: (m['version_number'] as String?) ?? '',
        gameVersions:
            (m['game_versions'] as List?)?.whereType<String>().toList() ??
                <String>[],
        loaders: (m['loaders'] as List?)?.whereType<String>().toList() ??
            <String>[],
        url: urlValue,
        filename: filename,
        date:
            DateTime.tryParse((m['date_published'] as String?) ?? '') ??
                DateTime(1970),
        size: (file['size'] as num?)?.toInt() ?? 0,
      ));
    }
    return out;
  }

}
