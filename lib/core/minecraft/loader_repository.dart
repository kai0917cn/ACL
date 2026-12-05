import '../network/downloader.dart';
import 'version_config.dart';

/// 加载器类型。界面上的下拉项与安装逻辑共用这一份枚举。
enum LoaderKind { vanilla, fabric, quilt, forge, neoforge }

extension LoaderKindInfo on LoaderKind {
  String get label {
    switch (this) {
      case LoaderKind.vanilla:
        return '原版';
      case LoaderKind.fabric:
        return 'Fabric';
      case LoaderKind.quilt:
        return 'Quilt';
      case LoaderKind.forge:
        return 'Forge';
      case LoaderKind.neoforge:
        return 'NeoForge';
    }
  }

  String get category => this == LoaderKind.vanilla ? '原版' : label;

  bool get isFabricLike =>
      this == LoaderKind.fabric || this == LoaderKind.quilt;

  bool get needsJavaInstaller =>
      this == LoaderKind.forge || this == LoaderKind.neoforge;
}

/// 一个可选的加载器版本。
class LoaderVersion {
  const LoaderVersion({
    required this.version,
    required this.label,
    this.stable = true,
    this.extra = const <String, dynamic>{},
  });

  final String version;
  final String label;
  final bool stable;

  /// Fabric 条目里带 intermediary 版本，安装 profile 时需要。
  final Map<String, dynamic> extra;
}

/// OptiFine 版本（来自 BMCLAPI 的 OptiFine 接口）。
class OptiFineVersion {
  const OptiFineVersion({
    required this.type,
    required this.patch,
    required this.filename,
    required this.forge,
    required this.preview,
  });

  final String type;
  final String patch;
  final String filename;
  final String forge;
  final bool preview;

  String get label => filename.replaceAll('.jar', '');
}

/// Modrinth 上的一个文件（目前用于 OptiFabric）。
class RemoteModFile {
  const RemoteModFile({required this.url, required this.filename});

  final String url;
  final String filename;
}

/// 各加载器的版本列表 / 安装源。全部走镜像优先的 Downloader。
class LoaderRepository {
  LoaderRepository._();

  static const String _fabricMeta = 'https://meta.fabricmc.net/v2';
  static const String _quiltMeta = 'https://meta.quiltmc.org/v3';
  static const String _forgeMaven =
      'https://maven.minecraftforge.net/net/minecraftforge/forge';
  static const String _neoforgeMaven =
      'https://maven.neoforged.net/releases/net/neoforged';
  static const String _fabricApiMaven =
      'https://maven.fabricmc.net/net/fabricmc/fabric-api/fabric-api';

  /// Fabric 加载器列表：/v2/versions/loader/:game_version，新版本在前。
  static Future<List<LoaderVersion>> fabricLoaders(
    Downloader downloader,
    String mcVersion,
  ) async {
    final Object? raw = await downloader.fetchJsonValue(
      '$_fabricMeta/versions/loader/$mcVersion',
    );
    if (raw is! List) return <LoaderVersion>[];
    final List<LoaderVersion> result = <LoaderVersion>[];
    for (final Object? item in raw) {
      if (item is! Map) continue;
      final Map<String, dynamic> loader = _asMap(item['loader']);
      final Object? version = loader['version'];
      if (version is! String || version.isEmpty) continue;
      final Object? intermediary = _asMap(item['intermediary'])['version'];
      result.add(
        LoaderVersion(
          version: version,
          label: version,
          stable: loader['stable'] == true,
          extra: <String, dynamic>{
            if (intermediary is String) 'intermediary': intermediary,
          },
        ),
      );
    }
    return result;
  }

  /// Quilt 加载器列表：/v3/versions/loader/:game_version。
  static Future<List<LoaderVersion>> quiltLoaders(
    Downloader downloader,
    String mcVersion,
  ) async {
    final Object? raw = await downloader.fetchJsonValue(
      '$_quiltMeta/versions/loader/$mcVersion',
    );
    if (raw is! List) return <LoaderVersion>[];
    final List<LoaderVersion> result = <LoaderVersion>[];
    for (final Object? item in raw) {
      if (item is! Map) continue;
      final Map<String, dynamic> loader = _asMap(item['loader']);
      final Object? version = loader['version'];
      if (version is! String || version.isEmpty) continue;
      result.add(
        LoaderVersion(
          version: version,
          label: version,
          stable: !version.contains('-beta'),
        ),
      );
    }
    return result;
  }

  /// Forge 版本列表：maven-metadata.xml 里筛 `<mc>-<build>`。
  static Future<List<LoaderVersion>> forgeVersions(
    Downloader downloader,
    String mcVersion,
  ) async {
    final String xml = await downloader.fetchText(
      '$_forgeMaven/maven-metadata.xml',
    );
    final String prefix = '$mcVersion-';
    final List<String> versions =
        _xmlVersions(xml).where((String v) => v.startsWith(prefix)).toList();
    versions.sort(VersionConfig.compareVersionDesc);
    return <LoaderVersion>[
      for (final String version in versions)
        LoaderVersion(
          version: version,
          label: version.substring(prefix.length),
        ),
    ];
  }

  /// NeoForge 版本列表：
  /// - 1.20.1 用 `net/neoforged/forge` 老坐标；
  /// - 其他版本用 `net/neoforged/neoforge`，版本号前缀由 MC 版本映射。
  static Future<List<LoaderVersion>> neoforgeVersions(
    Downloader downloader,
    String mcVersion,
  ) async {
    final List<int> numbers = RegExp(r'\d+')
        .allMatches(mcVersion)
        .map((RegExpMatch m) => int.parse(m.group(0)!))
        .toList();
    if (numbers.length < 2) return <LoaderVersion>[];
    final int major = numbers[0];
    final int minor = numbers[1];
    final int patch = numbers.length > 2 ? numbers[2] : 0;
    if (major != 1) return <LoaderVersion>[];
    if (minor < 20 || (minor == 20 && patch < 1)) {
      return <LoaderVersion>[]; // NeoForge 从 1.20.1 才开始
    }

    if (minor == 20 && patch == 1) {
      final String xml = await downloader.fetchText(
        '$_neoforgeMaven/forge/maven-metadata.xml',
      );
      final List<String> versions = _xmlVersions(xml)
          .where((String v) => v.startsWith('1.20.1-'))
          .toList();
      versions.sort(VersionConfig.compareVersionDesc);
      return <LoaderVersion>[
        for (final String version in versions)
          LoaderVersion(
            version: version,
            label: version.substring('1.20.1-'.length),
            stable: !version.contains('-beta'),
          ),
      ];
    }

    final String prefix = '$minor.${patch == 0 ? 0 : patch}';
    final String xml = await downloader.fetchText(
      '$_neoforgeMaven/neoforge/maven-metadata.xml',
    );
    final List<String> versions = _xmlVersions(xml)
        .where((String v) => v.startsWith('$prefix.'))
        .toList();
    versions.sort(VersionConfig.compareVersionDesc);
    return <LoaderVersion>[
      for (final String version in versions)
        LoaderVersion(
          version: version,
          label: version,
          stable: !version.contains('-beta'),
        ),
    ];
  }

  /// Fabric API 版本：maven-metadata 里筛 `+<mc>` 后缀。
  static Future<List<LoaderVersion>> fabricApiVersions(
    Downloader downloader,
    String mcVersion,
  ) async {
    final String xml = await downloader.fetchText(
      '$_fabricApiMaven/maven-metadata.xml',
    );
    final String suffix = '+$mcVersion';
    final List<String> versions =
        _xmlVersions(xml).where((String v) => v.endsWith(suffix)).toList();
    versions.sort(VersionConfig.compareVersionDesc);
    return <LoaderVersion>[
      for (final String version in versions)
        LoaderVersion(version: version, label: version),
    ];
  }

  /// OptiFine 版本列表（BMCLAPI 专属接口）。
  static Future<List<OptiFineVersion>> optifineVersions(
    Downloader downloader,
    String mcVersion,
  ) async {
    final Object? raw = await downloader.fetchJsonValue(
      'https://bmclapi2.bangbang93.com/optifine/$mcVersion',
    );
    if (raw is! List) return <OptiFineVersion>[];
    final List<OptiFineVersion> result = <OptiFineVersion>[];
    for (final Object? item in raw) {
      if (item is! Map) continue;
      final Object? type = item['type'];
      final Object? patch = item['patch'];
      final Object? filename = item['filename'];
      if (type is! String || patch is! String || filename is! String) {
        continue;
      }
      result.add(
        OptiFineVersion(
          type: type,
          patch: patch,
          filename: filename,
          forge: item['forge'] is String ? item['forge'] as String : '',
          preview: filename.contains('preview') || patch.startsWith('pre'),
        ),
      );
    }
    // 稳定版优先
    result.sort((OptiFineVersion a, OptiFineVersion b) {
      if (a.preview != b.preview) return a.preview ? 1 : -1;
      return 0;
    });
    return result;
  }

  /// OptiFabric：Fabric + OptiFine 组合需要的兼容层，来自 Modrinth。
  static Future<RemoteModFile?> optifabric(
    Downloader downloader,
    String mcVersion,
  ) async {
    final String gameVersions = Uri.encodeComponent('["$mcVersion"]');
    final String loaders = Uri.encodeComponent('["fabric"]');
    final Object? raw = await downloader.fetchJsonValue(
      'https://api.modrinth.com/v2/project/optifabric/version'
      '?game_versions=$gameVersions&loaders=$loaders',
    );
    if (raw is! List || raw.isEmpty) return null;
    final Map<String, dynamic> first = _asMap(raw.first);
    final Object? files = first['files'];
    if (files is! List || files.isEmpty) return null;
    final Map<String, dynamic> file = _asMap(files.first);
    final Object? url = file['url'];
    final Object? filename = file['filename'];
    if (url is! String || url.isEmpty || filename is! String) return null;
    return RemoteModFile(url: url, filename: filename);
  }

  /// Fabric API 的 jar 下载地址。
  static String fabricApiUrl(String version) {
    return '$_fabricApiMaven/$version/fabric-api-$version.jar';
  }

  /// Forge 安装器地址。
  static String forgeInstallerUrl(String version) {
    return '$_forgeMaven/$version/forge-$version-installer.jar';
  }

  /// NeoForge 安装器地址（区分 1.20.1 的 forge 坐标）。
  static String neoforgeInstallerUrl(String version) {
    if (version.startsWith('1.20.1-')) {
      return '$_neoforgeMaven/forge/$version/forge-$version-installer.jar';
    }
    return '$_neoforgeMaven/neoforge/$version/neoforge-$version-installer.jar';
  }

  /// OptiFine 安装包地址。
  static String optifineUrl(
    String mcVersion,
    OptiFineVersion version,
  ) {
    return 'https://bmclapi2.bangbang93.com/optifine/$mcVersion'
        '/${version.type}/${version.patch}';
  }

  static List<String> _xmlVersions(String xml) {
    return <String>[
      for (final RegExpMatch match
          in RegExp(r'<version>([^<]+)</version>').allMatches(xml))
        match.group(1)!.trim(),
    ];
  }

  static Map<String, dynamic> _asMap(Object? value) {
    return value is Map
        ? Map<String, dynamic>.from(value)
        : <String, dynamic>{};
  }
}
