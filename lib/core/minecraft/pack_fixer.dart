import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

/// 光影/资源包「套娃」检测与修复：
/// 很多玩家下载的 zip 根目录只有一个文件夹（如 `SODIUM-XXX/shaders/...`），
/// 直接丢进 shaderpacks 会不生效。检测到后可一键把内层内容解压成文件夹包。
class PackFixer {
  PackFixer._();

  /// 检测目录下所有"套娃"zip（根目录只有一个顶层文件夹且包体内容都在里面）。
  static Future<List<File>> scanNested(Directory dir) async {
    if (!dir.existsSync()) return <File>[];
    final List<File> out = <File>[];
    for (final FileSystemEntity e in dir.listSync(followLinks: false)) {
      if (e is! File) continue;
      if (!e.path.toLowerCase().endsWith('.zip')) continue;
      try {
        if (await isNested(e)) out.add(e);
      } catch (_) {
        // 损坏 zip 跳过
      }
    }
    return out;
  }

  /// zip 根目录是否只有一个顶层文件夹（忽略空目录项）。
  static Future<bool> isNested(File zip) async {
    final Archive archive = ZipDecoder().decodeBytes(zip.readAsBytesSync());
    final Set<String> tops = <String>{};
    for (final ArchiveFile f in archive.files) {
      if (f.isFile) {
        final String top = f.name.split('/').first;
        if (top.isEmpty || top == '.') return false;
        tops.add(top);
        if (tops.length > 1) return false;
      }
    }
    return tops.length == 1;
  }

  /// 修复：把内层文件夹的内容解压到 `<zip 同名文件夹>/`，
  /// Minecraft 支持文件夹形式的光影/资源包。返回文件夹路径。
  static Future<String> fix(File zip) async {
    final Archive archive = ZipDecoder().decodeBytes(zip.readAsBytesSync());
    final String inner = _innerRoot(archive);
    final String folderName =
        p.basenameWithoutExtension(zip.path).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final Directory dest = Directory(
      p.join(p.dirname(zip.path), folderName),
    );
    await dest.create(recursive: true);
    for (final ArchiveFile f in archive.files) {
      if (!f.isFile) continue;
      String rel = f.name;
      if (inner.isNotEmpty) {
        if (!rel.startsWith('$inner/')) continue;
        rel = rel.substring(inner.length + 1);
      }
      if (rel.isEmpty || rel.contains('..')) continue; // 防路径穿越
      final File out = File(p.join(dest.path, rel));
      await out.parent.create(recursive: true);
      await out.writeAsBytes(f.content as List<int>, flush: true);
    }
    return dest.path;
  }

  /// 找根目录唯一的顶层文件夹名；无则返回空串。
  static String _innerRoot(Archive archive) {
    for (final ArchiveFile f in archive.files) {
      if (f.isFile) return f.name.split('/').first;
    }
    return '';
  }
}
