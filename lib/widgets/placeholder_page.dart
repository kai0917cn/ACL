import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'acl_icon.dart';

/// 未迁移页面的统一占位视图（内容区内部，不含侧边栏/窗口框）。
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final String icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 88,
            height: 88,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.card,
              shape: BoxShape.circle,
            ),
            child: AclIcon(name: icon, size: 40, color: AppColors.primary),
          ),
          const SizedBox(height: AppTheme.spacingLG),
          Text(
            title,
            style: TextStyle(
              fontSize: AppTheme.fontXL,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppTheme.spacingSM + 2),
          SizedBox(
            width: 340,
            child: Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.fontSM,
                height: 1.6,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
