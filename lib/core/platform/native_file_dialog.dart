import 'dart:convert';
import 'dart:io';

/// 免插件方案：通过系统命令调用原生「打开文件」对话框。
///
/// Windows：通过 PowerShell 调用 System.Windows.Forms.OpenFileDialog
/// （file_picker 插件在 Windows 构建需要符号链接/开发者模式，刻意不用）。
/// macOS：通过 osascript 调用 AppScript 的 choose file / choose folder。
class NativeFileDialog {
  NativeFileDialog._();

  /// macOS 侧的 UTI 类型映射（png → public.png）
  static const Map<String, String> _uti = <String, String>{
    'png': 'public.png',
    'jpg': 'public.jpeg',
    'jpeg': 'public.jpeg',
    'zip': 'com.pkware.zip-archive',
    'json': 'public.json',
  };

  /// 弹出单个文件选择对话框，返回选中文件的绝对路径；取消或失败返回 null。
  static Future<String?> pickFile({
    required String title,
    required String filterName,
    required List<String> extensions,
  }) async {
    if (!Platform.isWindows) return _pickFileAppleScript(title, extensions);
    // WinForms 过滤器模式必须带星号：*.png；写成 .png 会被视为非法模式
    final String ext = extensions
        .map((String e) => e.startsWith('.') ? '*$e' : '*.$e')
        .join(';');
    // 过滤器格式：名称1|*.a;*.b|名称2|*.*
    final String filter = '$filterName|$ext|所有文件|*.*';
    final String script =
        '[Console]::OutputEncoding=[System.Text.Encoding]::UTF8;'
        'Add-Type -AssemblyName System.Windows.Forms;'
        '\$d=New-Object System.Windows.Forms.OpenFileDialog;'
        "\$d.Title='$title';"
        "\$d.Filter='$filter';"
        // 默认打开「图片」目录，找不到再切「所有文件」
        '\$d.InitialDirectory=[Environment]::GetFolderPath("MyPictures");'
        '\$d.RestoreDirectory=\$true;'
        '\$d.CheckFileExists=\$true;'
        'if(\$d.ShowDialog()-eq[System.Windows.Forms.DialogResult]::OK){'
        '[Console]::Write(\$d.FileName)'
        '}';

    final ProcessResult result = await Process.run(
      'powershell',
      <String>['-NoProfile', '-STA', '-Command', script],
      stdoutEncoding: utf8,
    );
    if (result.exitCode != 0) return null;
    final String path = (result.stdout as String).trim();
    if (path.isEmpty) return null;
    return File(path).existsSync() ? path : null;
  }

  /// macOS：osascript choose file（按扩展名映射 UTI 过滤）。
  static Future<String?> _pickFileAppleScript(
    String title,
    List<String> extensions,
  ) async {
    final List<String> types = extensions
        .map((String e) => e.startsWith('.') ? e.substring(1) : e)
        .map((String e) => _uti[e] ?? e)
        .toList();
    final String typeList = types.isEmpty
        ? ''
        : ' of type {${types.map((String t) => '"$t"').join(', ')}}';
    final List<String> script = <String>[
      'set f to choose file with prompt "$title"$typeList',
      'return POSIX path of f',
    ];
    final List<String> args = <String>[];
    for (final String line in script) {
      args..add('-e')..add(line);
    }
    final ProcessResult result = await Process.run(
      'osascript',
      args,
      stdoutEncoding: utf8,
    );
    if (result.exitCode != 0) return null;
    final String path = (result.stdout as String).trim();
    if (path.isEmpty) return null;
    return File(path).existsSync() ? path : null;
  }

  /// 弹出文件夹选择对话框，返回选中目录的绝对路径；取消或失败返回 null。
  static Future<String?> pickFolder({required String title}) async {
    if (!Platform.isWindows) {
      final ProcessResult result = await Process.run(
        'osascript',
        <String>[
          '-e',
          'set f to choose folder with prompt "$title"',
          '-e',
          'return POSIX path of f',
        ],
        stdoutEncoding: utf8,
      );
      if (result.exitCode != 0) return null;
      final String path = (result.stdout as String).trim();
      return path.isEmpty ? null : path;
    }
    final String script =
        '[Console]::OutputEncoding=[System.Text.Encoding]::UTF8;'
        'Add-Type -AssemblyName System.Windows.Forms;'
        '\$d=New-Object System.Windows.Forms.FolderBrowserDialog;'
        "\$d.Description='$title';"
        '\$d.ShowNewFolderButton=\$true;'
        'if(\$d.ShowDialog()-eq[System.Windows.Forms.DialogResult]::OK){'
        '[Console]::Write(\$d.SelectedPath)'
        '}';
    final ProcessResult result = await Process.run(
      'powershell',
      <String>['-NoProfile', '-STA', '-Command', script],
      stdoutEncoding: utf8,
    );
    if (result.exitCode != 0) return null;
    final String path = (result.stdout as String).trim();
    return path.isEmpty ? null : path;
  }
}
