import 'package:flutter/material.dart';

import '../core/download/modrinth_repository.dart';
import '../theme/app_theme.dart';
import 'acl_icon.dart';

/// Modrinth 版本选择窗口：点「下载」后弹出该项目全部发布版本，
/// 与下载游戏版本的流程一致——列出新→旧全部版本，点一条即开始下载。
Future<ModrinthVersion?> showModVersionPicker(
  BuildContext context,
  String title,
  List<ModrinthVersion> versions,
) {
  return showDialog<ModrinthVersion>(
    context: context,
    builder: (BuildContext ctx) =>
        ModVersionPickerDialog(title: title, versions: versions),
  );
}

class ModVersionPickerDialog extends StatelessWidget {
  const ModVersionPickerDialog({
    super.key,
    required this.title,
    required this.versions,
  });

  final String title;
  final List<ModrinthVersion> versions;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      ),
      child: Container(
        width: 560,
        constraints: const BoxConstraints(maxHeight: 640),
        padding: const EdgeInsets.all(AppTheme.spacingLG),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                AclIcon(name: 'download', size: 22, color: AppColors.primary),
                const SizedBox(width: AppTheme.spacingSM),
                Expanded(
                  child: Text(
                    '选择 $title 的版本',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontLG,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  '${versions.length} 个版本',
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.spacingMD),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: versions.length,
                separatorBuilder: (BuildContext c, int i) =>
                    const SizedBox(height: 6),
                itemBuilder: (BuildContext c, int i) =>
                    _VersionRow(version: versions[i]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VersionRow extends StatefulWidget {
  const _VersionRow({required this.version});

  final ModrinthVersion version;

  @override
  State<_VersionRow> createState() => _VersionRowState();
}

class _VersionRowState extends State<_VersionRow> {
  bool _hover = false;

  String get _sizeText {
    final int kb = widget.version.size ~/ 1024;
    if (kb >= 1024) return '${(kb / 1024).toStringAsFixed(1)} MB';
    return '$kb KB';
  }

  String get _dateText {
    final DateTime d = widget.version.date;
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  String get _metaText {
    final String gv = widget.version.gameVersions.isEmpty
        ? '未知版本'
        : widget.version.gameVersions.take(3).join(' / ');
    final String ld = widget.version.loaders.isEmpty
        ? '通用'
        : widget.version.loaders.join(' / ');
    return 'MC $gv · $ld · $_sizeText · $_dateText';
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: () => Navigator.of(context).pop(widget.version),
        child: AnimatedContainer(
          duration: AppTheme.animFast,
          padding: const EdgeInsets.symmetric(
            horizontal: AppTheme.spacingMD,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: _hover ? AppColors.primary.withValues(alpha: 0.08) : AppColors.card,
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            border: Border.all(
              color: _hover ? AppColors.primary : AppColors.cardHover,
            ),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.version.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTheme.fontSM,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _metaText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTheme.fontXS,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTheme.spacingSM),
              AclIcon(
                name: 'download',
                size: 16,
                color: _hover ? AppColors.primary : AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
