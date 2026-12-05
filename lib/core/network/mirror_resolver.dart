/// 逐行翻译 backend/mirrors.py：
/// BMCLAPI 镜像优先、官方源兜底，保证国内网络下也能稳定安装版本。
///
/// 映射规则对齐 PCL2 等主流启动器实践：
/// - objects（resources.download.minecraft.net/{xx}/{hash}）→ bmclapi/assets/...
/// - libraries（libraries.minecraft.net/...）→ bmclapi/maven/...
/// - 版本 JSON / assetIndex / client.jar（piston-meta、piston-data 的 /v1/packages/...）→ bmclapi/v1/packages/...
/// - version_manifest → bmclapi/mc/game/version_manifest...
/// - Fabric meta（meta.fabricmc.net/v2/...）→ bmclapi/fabric-meta/v2/...
/// - Quilt meta（meta.quiltmc.org/v3/...）→ bmclapi/quilt-meta/v3/...
/// - Forge maven（files.minecraftforge.net/maven、maven.minecraftforge.net）→ bmclapi/maven/...
/// - NeoForge maven（maven.neoforged.net/releases/...）→ bmclapi/maven/...
class MirrorResolver {
  MirrorResolver._();

  static const String _bmclapi = 'https://bmclapi2.bangbang93.com';

  /// 官方前缀 → BMCLAPI 前缀，按顺序逐条匹配。
  static const List<List<String>> _prefixMap = <List<String>>[
    <String>[
      'https://resources.download.minecraft.net/',
      '$_bmclapi/assets/',
    ],
    <String>[
      'http://resources.download.minecraft.net/',
      '$_bmclapi/assets/',
    ],
    <String>[
      'https://libraries.minecraft.net/',
      '$_bmclapi/maven/',
    ],
    <String>[
      'https://piston-data.mojang.com/v1/packages/',
      '$_bmclapi/v1/packages/',
    ],
    <String>[
      'https://piston-meta.mojang.com/v1/packages/',
      '$_bmclapi/v1/packages/',
    ],
    <String>[
      'https://launchermeta.mojang.com/v1/packages/',
      '$_bmclapi/v1/packages/',
    ],
    <String>[
      'https://piston-meta.mojang.com/mc/game/version_manifest',
      '$_bmclapi/mc/game/version_manifest',
    ],
    <String>[
      'https://launchermeta.mojang.com/mc/game/version_manifest',
      '$_bmclapi/mc/game/version_manifest',
    ],
    <String>[
      'https://meta.fabricmc.net/v2/',
      '$_bmclapi/fabric-meta/v2/',
    ],
    <String>[
      'https://meta.quiltmc.org/v3/',
      '$_bmclapi/quilt-meta/v3/',
    ],
    <String>[
      'https://maven.quiltmc.org/repository/release/',
      '$_bmclapi/maven/',
    ],
    // Forge 老版安装 JSON 用 files.minecraftforge.net/maven（含 http），
    // 新版库地址用 maven.minecraftforge.net，统一指向 BMCLAPI 的 maven 代理。
    <String>[
      'https://files.minecraftforge.net/maven/',
      '$_bmclapi/maven/',
    ],
    <String>[
      'http://files.minecraftforge.net/maven/',
      '$_bmclapi/maven/',
    ],
    <String>[
      'https://maven.minecraftforge.net/',
      '$_bmclapi/maven/',
    ],
    // NeoForge 的 installer / 依赖均在 releases 仓库下，统一映射到 /maven
    <String>[
      'https://maven.neoforged.net/releases/',
      '$_bmclapi/maven/',
    ],
  ];

  /// 官方 URL → BMCLAPI 等价 URL；无映射时返回空串。
  static String mirrorUrl(String url) {
    for (final List<String> pair in _prefixMap) {
      final String source = pair[0];
      if (url.startsWith(source)) {
        return pair[1] + url.substring(source.length);
      }
    }
    return '';
  }

  /// 下载候选顺序：镜像在前、官方兜底；无映射则只有官方。
  static List<String> candidates(String url) {
    final String mirror = mirrorUrl(url);
    return mirror.isEmpty ? <String>[url] : <String>[mirror, url];
  }
}
