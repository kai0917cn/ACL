import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../widgets/acl_icon.dart';

/// 帮助与反馈页（对应老版 qml/pages/HelpPage.qml）：
/// ACL 简介 + 官方群号一键复制 + 常见问题。
class HelpPage extends StatelessWidget {
  const HelpPage({
    super.key,
    required this.onToast,
  });

  final ValueChanged<String> onToast;

  // 官方玩家交流群（硬编码，与老版一致）
  static const String groupNumber = '1134249808';

  static const List<Map<String, String>> faqs = <Map<String, String>>[
    <String, String>{
      'q': '怎么安装 Java？',
      'a':
          '推荐 Adoptium（Eclipse Temurin）JDK 21：到 adoptium.net 下载 Windows x64 的 .msi 安装包，'
              '一路下一步装完即可。回到【设置】页点“重新检测 Java”，ACL 会自动找到它。'
              '老版本（1.16 及以下）另需 JDK 8/17，ACL 也会自动匹配。',
    },
    <String, String>{
      'q': '版本下载慢或失败？',
      'a': 'ACL 已默认走 BMCLAPI 国内镜像，失败自动重试并回退官方源。若仍失败，检查网络后'
          '在【版本】页点【刷新】重试；已下载的文件不会重复下载。',
    },
    <String, String>{
      'q': '怎么玩 Mod？',
      'a': '先在【版本】页装好一个原版，再点该版本卡片上的【安装 Fabric】或【安装 Forge】，'
          '装完后在【下载中心】搜索 Mod，点【下载】会弹出全部版本列表，选一个装进目标版本；'
          '也可以直接把整合包压缩包导入，会自动识别深层的 mods/config 目录。',
    },
    <String, String>{
      'q': '启动时提示“Mod 缺失前置”怎么办？',
      'a': '这是启动前的自动检测：你装的 Mod 还缺它的前置 Mod。按提示的 Mod ID 去【下载中心】'
          '搜索下载即可；也可以点主页【一键极速优化】，会自动装好优化三件套并补齐缺失前置。'
          '确认不影响时也可以选【强制启动】。',
    },
    <String, String>{
      'q': '换版本要重玩存档怎么办？',
      'a': '用侧边栏的【存档管理】：选好源版本和目标版本，点【一键转移存档】。'
          '版本降级会弹红色警告（老版本读新存档可能损坏数据）；同名世界不会被覆盖。',
    },
    <String, String>{
      'q': '游戏卡顿怎么办？',
      'a': '点主页【一键极速优化】：Fabric 版自动装 Sodium/Lithium/Iris，'
          'Forge 版自动装 Embeddium/FerriteCore/Oculus，前置也会自动补齐。'
          '下载完成后重启游戏即可感受帧率提升。',
    },
    <String, String>{
      'q': '空间不够 / 光影资源包不生效？',
      'a': '【存档管理】页底部有【空间清理大师】，可一键清掉日志和崩溃报告（绝不碰存档）。'
          '光影/资源包丢进去没反应，多半是 zip 套娃结构，到【下载中心 → 整合包】'
          '点【套娃检测修复】一键解压修复。',
    },
  ];

  Future<void> _copyGroup() async {
    await Clipboard.setData(const ClipboardData(text: groupNumber));
    onToast('群号已复制');
  }

  // 新手指南 Wiki 条目（内容来源：Minecraft 中文 Wiki）
  static const List<Map<String, String>> wikiLinks = <Map<String, String>>[
    <String, String>{
      'title': 'Minecraft Wiki 主页',
      'url': 'https://zh.minecraft.wiki/',
    },
    <String, String>{
      'title': '新手手册（第一夜怎么活）',
      'url': 'https://zh.minecraft.wiki/w/%E6%95%99%E7%A8%8B/%E6%96%B0%E6%89%8B%E6%89%8B%E5%86%8C',
    },
    <String, String>{
      'title': '安装数据包 / Mod 教程',
      'url': 'https://zh.minecraft.wiki/w/%E6%95%99%E7%A8%8B/%E5%AE%89%E8%A3%85%E6%95%B0%E6%8D%AE%E5%8C%85',
    },
  ];

  /// 系统浏览器打开 Wiki 页面（零插件，跨平台调起）。
  Future<void> _openWiki(String url) async {
    try {
      if (Platform.isMacOS) {
        await Process.start('open', <String>[url]);
      } else {
        await Process.start(
          'rundll32',
          <String>['url.dll,FileProtocolHandler', url],
        );
      }
      onToast('已在浏览器打开 Wiki');
    } catch (_) {
      onToast('打开浏览器失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.spacingLG,
        AppTheme.spacingMD,
        AppTheme.spacingLG,
        AppTheme.spacingLG,
      ),
      children: <Widget>[
        // 标题
        Row(
          children: <Widget>[
            AclIcon(name: '❔', size: 28, color: AppColors.primary),
            const SizedBox(width: AppTheme.spacingSM),
            Text(
              '帮助与反馈',
              style: TextStyle(
                fontSize: AppTheme.fontXL,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTheme.spacingLG),
        // ── ACL 简介 ──
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '关于 Aurora Craft Launcher（ACL）',
                style: TextStyle(
                  fontSize: AppTheme.fontLG,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: AppTheme.spacingSM),
              Text(
                'ACL 是为 MC 玩家编写的 Minecraft Java 版启动器：'
                '一键安装原版/Fabric/Forge、国内镜像加速下载、Mod 下载与缺失前置自动检测、'
                '皮肤四视角预览、存档转移、空间清理、一键极速优化三件套。'
                '反馈问题欢迎加群，看到都会回。',
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  color: AppColors.textPrimary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTheme.spacingLG),
        // ── 官方玩家交流群（显眼展示 + 一键复制）──
        Container(
          height: 76,
          padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingLG),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            border: Border.all(color: AppColors.primary),
          ),
          child: Row(
            children: <Widget>[
              AclIcon(name: 'user', size: 22, color: AppColors.primary),
              const SizedBox(width: AppTheme.spacingSM),
              Expanded(
                child: Text(
                  '官方玩家交流群：$groupNumber',
                  style: TextStyle(
                    fontSize: AppTheme.fontLG,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              _copyButton(),
            ],
          ),
        ),
        const SizedBox(height: AppTheme.spacingLG),
        // ── 常见问题 ──
        Text(
          '常见问题',
          style: TextStyle(
            fontSize: AppTheme.fontLG,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: AppTheme.spacingMD),
        for (int i = 0; i < faqs.length; i++) ...<Widget>[
          _card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${i + 1}. ${faqs[i]['q']}',
                  style: TextStyle(
                    fontSize: AppTheme.fontMD,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingXS),
                Text(
                  faqs[i]['a']!,
                  style: TextStyle(
                    fontSize: AppTheme.fontSM,
                    color: AppColors.textPrimary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
            padding: AppTheme.spacingMD,
          ),
          if (i < faqs.length - 1) const SizedBox(height: AppTheme.spacingMD),
        ],
        const SizedBox(height: AppTheme.spacingLG),
        // ── 新手指南（打开网页看，内容来自 Minecraft 中文 Wiki）──
        Text(
          '新手指南',
          style: TextStyle(
            fontSize: AppTheme.fontLG,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: AppTheme.spacingMD),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (int i = 0; i < wikiLinks.length; i++) ...<Widget>[
                _PressableScale(
                  onTap: () => _openWiki(wikiLinks[i]['url']!),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: AppTheme.spacingSM,
                      horizontal: AppTheme.spacingSM,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusSM),
                    ),
                    child: Row(
                      children: <Widget>[
                        AclIcon(
                            name: 'folder',
                            size: 16,
                            color: AppColors.primary),
                        const SizedBox(width: AppTheme.spacingSM),
                        Expanded(
                          child: Text(
                            wikiLinks[i]['title']!,
                            style: TextStyle(
                              fontSize: AppTheme.fontSM,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        Text(
                          '打开网页 ↗',
                          style: TextStyle(
                            fontSize: AppTheme.fontXS,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (i < wikiLinks.length - 1)
                  const SizedBox(height: AppTheme.spacingXS),
              ],
              const SizedBox(height: AppTheme.spacingSM),
              Text(
                '内容来源：Minecraft 中文 Wiki（zh.minecraft.wiki），'
                '遵循 CC BY-NC-SA 3.0 协议，由社区共同编写维护。',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                  height: 1.4,
                ),
              ),
            ],
          ),
          padding: AppTheme.spacingMD,
        ),
        const SizedBox(height: AppTheme.spacingLG),
        Text(
          '反馈方式：把【崩溃分析】内容或问题发到群里，看到都会回。',
          style: TextStyle(
            fontSize: AppTheme.fontXS,
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: AppTheme.spacingXS),
        Text(
          'Aurora Craft Launcher © 2026 kai0917cn 版权所有',
          style: TextStyle(
            fontSize: AppTheme.fontXS,
            color: AppColors.textMuted,
          ),
        ),
      ],
    );
  }

  Widget _card(Widget child, {double padding = AppTheme.spacingLG}) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      ),
      child: child,
    );
  }

  /// 一键复制群号按钮（按住 0.94 回弹，对应老版 TippedMouseArea 行为）
  Widget _copyButton() {
    return _PressableScale(
      onTap: _copyGroup,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingLG),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const AclIcon(
                name: 'folder', size: 16, color: AppColors.textOnPrimary),
            const SizedBox(width: AppTheme.spacingXS),
            Text(
              '一键复制群号',
              style: TextStyle(
                fontSize: AppTheme.fontSM,
                fontWeight: FontWeight.w700,
                color: AppColors.textOnPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 按下 0.94 缩放 + OutBack 回弹（对齐老版 Behavior on scale）
class _PressableScale extends StatefulWidget {
  const _PressableScale({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<_PressableScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1.0,
        duration: AppTheme.animNormal,
        curve: AppTheme.easingType,
        child: widget.child,
      ),
    );
  }
}
