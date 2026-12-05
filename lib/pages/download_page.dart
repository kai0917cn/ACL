import 'package:flutter/material.dart';

import '../core/download/download_center.dart';
import '../core/minecraft/loader_installer.dart';
import '../core/minecraft/loader_repository.dart';
import '../core/minecraft/version_manager.dart';
import '../core/minecraft/version_manifest.dart';
import '../core/network/downloader.dart';
import '../theme/app_theme.dart';
import '../widgets/acl_icon.dart';
import '../widgets/mr_search_panel.dart';

/// 独立「下载游戏」页：左侧选 Minecraft 版本，右侧配置加载器 /
/// Fabric API / OptiFine / 版本名 / 版本隔离，然后一键安装。
class DownloadPage extends StatefulWidget {
  const DownloadPage({
    super.key,
    required this.manager,
    required this.center,
    required this.onToast,
  });

  final VersionManager manager;
  final DownloadCenter center;
  final ValueChanged<String> onToast;

  @override
  State<DownloadPage> createState() => _DownloadPageState();
}

class _DownloadPageState extends State<DownloadPage> {
  String _topTab =
      'versions'; // versions / mod / modpack / resourcepack / shader
  String _selectedId = '';
  String _configMc = '';

  LoaderKind _loader = LoaderKind.vanilla;
  List<LoaderVersion> _loaderVersions = <LoaderVersion>[];
  String? _loaderVersion;
  bool _loaderLoading = false;
  String _loaderError = '';
  int _loaderToken = 0;

  bool _fabricApi = false;
  List<LoaderVersion> _fabricApiVersions = <LoaderVersion>[];
  String? _fabricApiVersion;
  bool _fabricApiLoading = false;
  int _fabricApiToken = 0;

  bool _optifine = false;
  List<OptiFineVersion> _optifineVersions = <OptiFineVersion>[];
  OptiFineVersion? _optifineVersion;
  bool _optifineLoading = false;
  int _optifineToken = 0;

  bool _isolated = true;
  bool _nameEdited = false;
  final TextEditingController _nameController = TextEditingController();

  final Map<String, List<LoaderVersion>> _loaderCache =
      <String, List<LoaderVersion>>{};
  final Map<String, List<LoaderVersion>> _fabricApiCache =
      <String, List<LoaderVersion>>{};
  final Map<String, List<OptiFineVersion>> _optifineCache =
      <String, List<OptiFineVersion>>{};

  /// 页面内共享一个下载器：加载器版本查询与安装器复用同一组连接。
  late final Downloader _repoDownloader = Downloader();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.manager.entries.isEmpty) {
        widget.manager.fetchVersions();
      }
    });
  }

  @override
  void dispose() {
    _repoDownloader.close();
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.manager,
      builder: (BuildContext context, Widget? _) {
        final VersionManager manager = widget.manager;
        final List<String> ids = manager.versions;
        final String effective = _effectiveId(ids);
        _ensureConfig(effective);

        return Padding(
          padding: const EdgeInsets.all(AppTheme.spacingLG),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildHeader(manager),
              const SizedBox(height: AppTheme.spacingSM),
              _buildTopTabs(),
              const SizedBox(height: AppTheme.spacingMD),
              Expanded(
                child: _topTab == 'versions'
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Expanded(
                            child: _buildVersionPane(manager, ids, effective),
                          ),
                          const SizedBox(width: AppTheme.spacingMD),
                          SizedBox(
                            width: 380,
                            child: _buildConfigPane(manager),
                          ),
                        ],
                      )
                    : MrSearchPanel(
                        key: ValueKey<String>(_topTab),
                        center: widget.center,
                        type: _topTab,
                        onToast: widget.onToast,
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── 页头 ─────────────────────────────────
  Widget _buildHeader(VersionManager manager) {
    return Row(
      children: <Widget>[
        AclIcon(
          name: 'download',
          size: 28,
          color: AppColors.primary,
        ),
        const SizedBox(width: AppTheme.spacingSM),
        Text(
          '下载游戏',
          style: TextStyle(
            fontSize: AppTheme.fontXL,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(width: AppTheme.spacingSM),
        Text(
          '选版本 → 配加载器 → 一键安装',
          style: TextStyle(
            fontSize: AppTheme.fontXS,
            color: AppColors.textMuted,
          ),
        ),
        const Spacer(),
        _RefreshButton(
          loading: manager.loading,
          onTap: manager.fetchVersions,
        ),
      ],
    );
  }

  // ── 顶部标签栏：原版版本 / Mod 搜索 / 整合包 / 资源包 / 光影包 ──
  Widget _buildTopTabs() {
    return Row(
      children: <Widget>[
        _CategoryTab(
          label: '原版版本',
          selected: _topTab == 'versions',
          onTap: () => setState(() => _topTab = 'versions'),
        ),
        const SizedBox(width: AppTheme.spacingXS),
        _CategoryTab(
          label: 'Mod 搜索',
          selected: _topTab == 'mod',
          onTap: () => setState(() => _topTab = 'mod'),
        ),
        const SizedBox(width: AppTheme.spacingXS),
        _CategoryTab(
          label: '整合包',
          selected: _topTab == 'modpack',
          onTap: () => setState(() => _topTab = 'modpack'),
        ),
        const SizedBox(width: AppTheme.spacingXS),
        _CategoryTab(
          label: '资源包',
          selected: _topTab == 'resourcepack',
          onTap: () => setState(() => _topTab = 'resourcepack'),
        ),
        const SizedBox(width: AppTheme.spacingXS),
        _CategoryTab(
          label: '光影包',
          selected: _topTab == 'shader',
          onTap: () => setState(() => _topTab = 'shader'),
        ),
      ],
    );
  }

  // ── 左侧：分类 + 版本列表 ─────────────────
  Widget _buildVersionPane(
    VersionManager manager,
    List<String> ids,
    String effective,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            _CategoryTab(
              label: '正式版',
              selected: manager.category == 'release',
              onTap: () => manager.setCategory('release'),
            ),
            const SizedBox(width: AppTheme.spacingXS),
            _CategoryTab(
              label: '快照版',
              selected: manager.category == 'snapshot',
              onTap: () => manager.setCategory('snapshot'),
            ),
            const SizedBox(width: AppTheme.spacingXS),
            _CategoryTab(
              label: '远古版',
              selected: manager.category == 'old',
              onTap: () => manager.setCategory('old'),
            ),
          ],
        ),
        const SizedBox(height: AppTheme.spacingMD),
        Expanded(child: _buildVersionList(manager, ids, effective)),
      ],
    );
  }

  Widget _buildVersionList(
    VersionManager manager,
    List<String> ids,
    String effective,
  ) {
    if (ids.isEmpty) {
      final bool hasError = manager.error.isNotEmpty;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            AclIcon(
              name: hasError ? 'warning' : 'clock',
              size: 36,
              color: hasError ? AppColors.warning : AppColors.textMuted,
            ),
            const SizedBox(height: AppTheme.spacingSM),
            Text(
              hasError ? '加载失败：${manager.error}' : '正在拉取版本清单…',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.fontSM,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: ids.length,
      separatorBuilder: (BuildContext context, int index) =>
          const SizedBox(height: 6),
      itemBuilder: (BuildContext context, int index) {
        final String id = ids[index];
        final VersionEntry? entry = _entryFor(manager, id);
        return _DownloadVersionRow(
          id: id,
          type: entry?.type ?? 'release',
          selected: id == effective,
          installed: manager.installedVersions.contains(id),
          onTap: () => _selectVersion(id),
        );
      },
    );
  }

  // ── 右侧：安装配置 ────────────────────────
  Widget _buildConfigPane(VersionManager manager) {
    final bool busy = manager.installing.isNotEmpty;
    final bool fabricLike = _loader.isFabricLike;

    return Container(
      padding: const EdgeInsets.all(AppTheme.spacingMD),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                AclIcon(
                  name: 'settings',
                  size: 20,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppTheme.spacingSM),
                Text(
                  '安装配置',
                  style: TextStyle(
                    fontSize: AppTheme.fontLG,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const Spacer(),
                if (busy)
                  Text(
                    '安装中…',
                    style: TextStyle(
                      fontSize: AppTheme.fontXS,
                      color: AppColors.primary,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppTheme.spacingMD),
            const _FieldLabel('Minecraft 版本'),
            const SizedBox(height: 6),
            Text(
              _configMc.isEmpty ? '请在左侧选择版本' : _configMc,
              style: TextStyle(
                fontSize: AppTheme.fontMD,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: AppTheme.spacingMD),
            const _FieldLabel('版本名称'),
            const SizedBox(height: 6),
            SizedBox(
              height: 42,
              child: TextField(
                controller: _nameController,
                enabled: !busy,
                onChanged: (_) => _nameEdited = true,
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  color: AppColors.textPrimary,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: AppColors.card,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                    borderSide: BorderSide(color: AppColors.cardHover),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                    borderSide: BorderSide(color: AppColors.primary),
                  ),
                  disabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                    borderSide: BorderSide(color: AppColors.cardHover),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppTheme.spacingMD),
            const _FieldLabel('加载器'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final LoaderKind kind in LoaderKind.values)
                  _LoaderPill(
                    label: kind.label,
                    selected: _loader == kind,
                    onTap: busy ? null : () => _onLoaderChanged(kind),
                  ),
              ],
            ),
            if (_loader != LoaderKind.vanilla) ...<Widget>[
              const SizedBox(height: AppTheme.spacingSM),
              _buildLoaderVersion(busy),
            ],
            if (fabricLike) ...<Widget>[
              const SizedBox(height: AppTheme.spacingSM),
              _buildFabricApiSection(busy),
            ],
            if (_loader != LoaderKind.neoforge) ...<Widget>[
              const SizedBox(height: AppTheme.spacingSM),
              _buildOptiFineSection(busy),
            ],
            const SizedBox(height: AppTheme.spacingSM),
            Row(
              children: <Widget>[
                Checkbox(
                  value: _isolated,
                  onChanged: busy
                      ? null
                      : (bool? value) =>
                          setState(() => _isolated = value ?? false),
                  activeColor: AppColors.primary,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity:
                      const VisualDensity(horizontal: -4, vertical: -4),
                  side: BorderSide(
                    color: AppColors.textMuted,
                    width: 1.5,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '版本隔离（推荐）',
                    style: TextStyle(
                      fontSize: AppTheme.fontSM,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(left: 32),
              child: Text(
                'Mod 与配置放入该版本目录，不污染其他版本',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                ),
              ),
            ),
            const SizedBox(height: AppTheme.spacingMD),
            _InstallButton(
              enabled: _canInstall(manager),
              busy: busy,
              onTap: () => _startInstall(),
            ),
            if (busy) ...<Widget>[
              const SizedBox(height: AppTheme.spacingMD),
              Text(
                manager.installStageText.isEmpty
                    ? '准备中…'
                    : manager.installStageText,
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(
                    begin: 0,
                    end: manager.progressTotal > 0
                        ? (manager.progressDone / manager.progressTotal)
                            .clamp(0.0, 1.0)
                        : 0,
                  ),
                  duration: AppTheme.animNormal,
                  curve: AppTheme.easingType,
                  builder: (BuildContext context, double value, Widget? _) {
                    return LinearProgressIndicator(
                      minHeight: 6,
                      value: manager.progressTotal > 0
                          ? value.clamp(0.0, 1.0)
                          : null,
                      backgroundColor: AppColors.cardHover,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        AppColors.primary,
                      ),
                    );
                  },
                ),
              ),
              if (manager.progressTotal > 0) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  '${manager.progressDone} / ${manager.progressTotal}',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ],
            if (manager.error.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppTheme.spacingMD),
              Container(
                padding: const EdgeInsets.all(AppTheme.spacingSM),
                decoration: BoxDecoration(
                  color: const Color(0x1FE9A03B),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                ),
                child: Text(
                  manager.error,
                  style: TextStyle(
                    fontSize: AppTheme.fontXS,
                    color: AppColors.warning,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLoaderVersion(bool busy) {
    if (_loaderLoading) {
      return const _InlineLoading(text: '正在获取加载器版本…');
    }
    if (_loaderError.isNotEmpty) {
      return _InlineError(
        text: _loaderError,
        onRetry: () => _loadLoaderVersions(_configMc, _loader),
      );
    }
    if (_loaderVersions.isEmpty) {
      return Text(
        'Minecraft $_configMc 暂无 ${_loader.label} 版本',
        style: TextStyle(
          fontSize: AppTheme.fontXS,
          color: AppColors.textMuted,
        ),
      );
    }
    return _Dropdown(
      value: _loaderVersion,
      items: <_DropItem>[
        for (final LoaderVersion version in _loaderVersions)
          _DropItem(
            value: version.version,
            label: version.stable ? version.label : '${version.label}  (beta)',
          ),
      ],
      enabled: !busy,
      hint: '选择 ${_loader.label} 版本',
      onChanged: (String value) {
        setState(() => _loaderVersion = value);
        _refreshDefaultName();
      },
    );
  }

  Widget _buildFabricApiSection(bool busy) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Checkbox(
              value: _fabricApi,
              onChanged: busy
                  ? null
                  : (bool? value) => _onFabricApiChanged(value ?? false),
              activeColor: AppColors.primary,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
              side: BorderSide(color: AppColors.textMuted, width: 1.5),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                'Fabric API',
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (_fabricApiLoading)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        if (_fabricApi) ...<Widget>[
          const SizedBox(height: 4),
          if (_fabricApiLoading)
            const _InlineLoading(text: '正在获取 Fabric API 版本…')
          else if (_fabricApiVersions.isEmpty)
            Text(
              '该 Minecraft 版本暂无 Fabric API',
              style: TextStyle(
                fontSize: AppTheme.fontXS,
                color: AppColors.warning,
              ),
            )
          else
            _Dropdown(
              value: _fabricApiVersion,
              items: <_DropItem>[
                for (final LoaderVersion version in _fabricApiVersions)
                  _DropItem(value: version.version, label: version.label),
              ],
              enabled: !busy,
              hint: '选择 Fabric API 版本',
              onChanged: (String value) =>
                  setState(() => _fabricApiVersion = value),
            ),
        ],
      ],
    );
  }

  Widget _buildOptiFineSection(bool busy) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Checkbox(
              value: _optifine,
              onChanged: busy
                  ? null
                  : (bool? value) => _onOptiFineChanged(value ?? false),
              activeColor: AppColors.primary,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
              side: BorderSide(color: AppColors.textMuted, width: 1.5),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                'OptiFine',
                style: TextStyle(
                  fontSize: AppTheme.fontSM,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (_optifineLoading)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        if (_optifine) ...<Widget>[
          const SizedBox(height: 4),
          if (_optifineLoading)
            const _InlineLoading(text: '正在获取 OptiFine 版本…')
          else if (_optifineVersions.isEmpty)
            Text(
              '该 Minecraft 版本暂无 OptiFine',
              style: TextStyle(
                fontSize: AppTheme.fontXS,
                color: AppColors.warning,
              ),
            )
          else
            _Dropdown(
              value: _optifineVersion?.patch,
              items: <_DropItem>[
                for (final OptiFineVersion version in _optifineVersions)
                  _DropItem(value: version.patch, label: version.label),
              ],
              enabled: !busy,
              hint: '选择 OptiFine 版本',
              onChanged: (String value) {
                OptiFineVersion? picked;
                for (final OptiFineVersion version in _optifineVersions) {
                  if (version.patch == value) {
                    picked = version;
                    break;
                  }
                }
                setState(() => _optifineVersion = picked);
                _refreshDefaultName();
              },
            ),
          if (_loader.isFabricLike)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '将自动安装 OptiFabric 兼容层',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                ),
              ),
            )
          else if (_loader == LoaderKind.vanilla)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '原版将调起 OptiFine 官方安装器，请在弹出的窗口内完成安装',
                style: TextStyle(
                  fontSize: AppTheme.fontXS,
                  color: AppColors.textMuted,
                ),
              ),
            ),
        ],
      ],
    );
  }

  // ── 状态与交互 ───────────────────────────
  String _effectiveId(List<String> ids) {
    if (ids.isEmpty) return '';
    if (_selectedId.isNotEmpty && ids.contains(_selectedId)) {
      return _selectedId;
    }
    return ids.first;
  }

  void _ensureConfig(String effective) {
    if (effective.isEmpty || effective == _configMc) return;
    _configMc = effective;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _configMc == effective) {
        _resetForVersion(effective);
      }
    });
  }

  void _selectVersion(String id) {
    if (widget.manager.installing.isNotEmpty || id == _configMc) return;
    setState(() {
      _selectedId = id;
      _configMc = id;
      _resetComponentState();
      _nameEdited = false;
    });
    _refreshDefaultName();
  }

  void _resetForVersion(String id) {
    setState(() {
      _selectedId = id;
      _resetComponentState();
      _nameEdited = false;
    });
    _refreshDefaultName();
  }

  void _resetComponentState() {
    _loader = LoaderKind.vanilla;
    _loaderVersions = <LoaderVersion>[];
    _loaderVersion = null;
    _loaderLoading = false;
    _loaderError = '';
    _loaderToken++;
    _fabricApi = false;
    _fabricApiVersions = <LoaderVersion>[];
    _fabricApiVersion = null;
    _fabricApiLoading = false;
    _fabricApiToken++;
    _optifine = false;
    _optifineVersions = <OptiFineVersion>[];
    _optifineVersion = null;
    _optifineLoading = false;
    _optifineToken++;
    _isolated = true;
  }

  void _onLoaderChanged(LoaderKind kind) {
    if (kind == _loader) return;
    setState(() {
      _loader = kind;
      _loaderVersions = <LoaderVersion>[];
      _loaderVersion = null;
      _loaderError = '';
      if (!kind.isFabricLike) {
        _fabricApi = false;
        _fabricApiVersions = <LoaderVersion>[];
        _fabricApiVersion = null;
      }
      if (kind == LoaderKind.neoforge) {
        _optifine = false;
        _optifineVersions = <OptiFineVersion>[];
        _optifineVersion = null;
      }
    });
    _refreshDefaultName();
    if (kind != LoaderKind.vanilla) {
      _loadLoaderVersions(_configMc, kind);
    }
    if (kind.isFabricLike) {
      _setFabricApi(true);
    }
  }

  void _onFabricApiChanged(bool value) {
    setState(() => _fabricApi = value);
    _setFabricApi(value);
  }

  void _setFabricApi(bool value) {
    if (!value) {
      setState(() {
        _fabricApi = false;
        _fabricApiVersions = <LoaderVersion>[];
        _fabricApiVersion = null;
      });
      return;
    }
    setState(() => _fabricApi = true);
    _loadFabricApiVersions(_configMc);
  }

  void _onOptiFineChanged(bool value) {
    setState(() => _optifine = value);
    _refreshDefaultName();
    if (value) {
      _loadOptiFineVersions(_configMc);
    } else {
      setState(() {
        _optifineVersions = <OptiFineVersion>[];
        _optifineVersion = null;
      });
    }
  }

  Future<void> _loadLoaderVersions(String mc, LoaderKind kind) async {
    if (mc.isEmpty || kind == LoaderKind.vanilla) return;
    final String key = '${kind.name}:$mc';
    final List<LoaderVersion>? cached = _loaderCache[key];
    if (cached != null) {
      setState(() {
        _loaderVersions = cached;
        _loaderVersion = cached.isNotEmpty ? cached.first.version : null;
        _loaderLoading = false;
        _loaderError = '';
      });
      _refreshDefaultName();
      return;
    }

    final int token = ++_loaderToken;
    setState(() {
      _loaderLoading = true;
      _loaderError = '';
      _loaderVersions = <LoaderVersion>[];
      _loaderVersion = null;
    });
    try {
      final List<LoaderVersion> versions;
      switch (kind) {
        case LoaderKind.fabric:
          versions = await LoaderRepository.fabricLoaders(_repoDownloader, mc);
        case LoaderKind.quilt:
          versions = await LoaderRepository.quiltLoaders(_repoDownloader, mc);
        case LoaderKind.forge:
          versions = await LoaderRepository.forgeVersions(_repoDownloader, mc);
        case LoaderKind.neoforge:
          versions =
              await LoaderRepository.neoforgeVersions(_repoDownloader, mc);
        case LoaderKind.vanilla:
          versions = <LoaderVersion>[];
      }
      if (!mounted || token != _loaderToken) return;
      _loaderCache[key] = versions;
      setState(() {
        _loaderLoading = false;
        _loaderVersions = versions;
        _loaderVersion = versions.isNotEmpty ? versions.first.version : null;
      });
      _refreshDefaultName();
    } catch (error) {
      if (!mounted || token != _loaderToken) return;
      setState(() {
        _loaderLoading = false;
        _loaderError = _errorText(error);
      });
    }
  }

  Future<void> _loadFabricApiVersions(String mc) async {
    if (mc.isEmpty) return;
    final List<LoaderVersion>? cached = _fabricApiCache[mc];
    if (cached != null) {
      setState(() {
        _fabricApiVersions = cached;
        _fabricApiVersion = cached.isNotEmpty ? cached.first.version : null;
        _fabricApiLoading = false;
      });
      return;
    }

    final int token = ++_fabricApiToken;
    setState(() {
      _fabricApiLoading = true;
      _fabricApiVersions = <LoaderVersion>[];
      _fabricApiVersion = null;
    });
    try {
      final List<LoaderVersion> versions =
          await LoaderRepository.fabricApiVersions(_repoDownloader, mc);
      if (!mounted || token != _fabricApiToken) return;
      _fabricApiCache[mc] = versions;
      setState(() {
        _fabricApiLoading = false;
        _fabricApiVersions = versions;
        _fabricApiVersion = versions.isNotEmpty ? versions.first.version : null;
        if (versions.isEmpty) _fabricApi = false;
      });
    } catch (error) {
      if (!mounted || token != _fabricApiToken) return;
      setState(() {
        _fabricApiLoading = false;
        _fabricApi = false;
      });
      widget.onToast('Fabric API 版本获取失败：${_errorText(error)}');
    }
  }

  Future<void> _loadOptiFineVersions(String mc) async {
    if (mc.isEmpty) return;
    final List<OptiFineVersion>? cached = _optifineCache[mc];
    if (cached != null) {
      setState(() {
        _optifineVersions = cached;
        _optifineVersion = cached.isNotEmpty ? cached.first : null;
        _optifineLoading = false;
      });
      _refreshDefaultName();
      return;
    }

    final int token = ++_optifineToken;
    setState(() {
      _optifineLoading = true;
      _optifineVersions = <OptiFineVersion>[];
      _optifineVersion = null;
    });
    try {
      final List<OptiFineVersion> versions =
          await LoaderRepository.optifineVersions(_repoDownloader, mc);
      if (!mounted || token != _optifineToken) return;
      _optifineCache[mc] = versions;
      setState(() {
        _optifineLoading = false;
        _optifineVersions = versions;
        _optifineVersion = versions.isNotEmpty ? versions.first : null;
        if (versions.isEmpty) _optifine = false;
      });
      _refreshDefaultName();
    } catch (error) {
      if (!mounted || token != _optifineToken) return;
      setState(() {
        _optifineLoading = false;
        _optifine = false;
      });
      widget.onToast('OptiFine 版本获取失败：${_errorText(error)}');
    }
  }

  void _refreshDefaultName() {
    if (_nameEdited) return;
    final String name = _defaultName(_configMc);
    if (_nameController.text != name) {
      _nameController.text = name;
    }
  }

  String _defaultName(String mc) {
    if (mc.isEmpty) return '';
    String base;
    switch (_loader) {
      case LoaderKind.vanilla:
        base = mc;
      case LoaderKind.fabric:
        base = '$mc-Fabric ${_loaderVersion ?? ''}';
      case LoaderKind.quilt:
        base = '$mc-Quilt ${_loaderVersion ?? ''}';
      case LoaderKind.forge:
        base = '$mc-Forge ${_loaderVersion ?? ''}';
      case LoaderKind.neoforge:
        base = '$mc-NeoForge ${_loaderVersion ?? ''}';
    }
    base = base.trim();
    if (_optifine && _optifineVersion != null) {
      base = '$base-OptiFine ${_optifineVersion!.patch}';
    }
    return base.trim();
  }

  bool _canInstall(VersionManager manager) {
    if (manager.installing.isNotEmpty) return false;
    if (_configMc.isEmpty) return false;
    if (_loader != LoaderKind.vanilla &&
        (_loaderVersion == null || _loaderLoading)) {
      return false;
    }
    if (_fabricApi && (_fabricApiVersion == null || _fabricApiLoading)) {
      return false;
    }
    if (_optifine && (_optifineVersion == null || _optifineLoading)) {
      return false;
    }
    return true;
  }

  Future<void> _startInstall() async {
    final VersionManager manager = widget.manager;
    if (!_canInstall(manager)) return;
    final VersionEntry? entry = _entryFor(manager, _configMc);
    if (entry == null) {
      widget.onToast('版本清单尚未加载完成');
      return;
    }

    LoaderVersion? loaderInfo;
    for (final LoaderVersion version in _loaderVersions) {
      if (version.version == _loaderVersion) {
        loaderInfo = version;
        break;
      }
    }

    final String name = _nameController.text.trim();
    final InstallPlan plan = InstallPlan(
      mcVersion: _configMc,
      mcVersionJsonUrl: entry.url,
      versionName: name.isEmpty ? _defaultName(_configMc) : name,
      loader: _loader,
      loaderVersion: _loader == LoaderKind.vanilla ? null : _loaderVersion,
      loaderMeta: loaderInfo?.extra ?? <String, dynamic>{},
      fabricApiVersion: _fabricApi ? _fabricApiVersion : null,
      optifine: _optifine ? _optifineVersion : null,
      isolated: _isolated,
    );

    final String? installed = await manager.installConfigured(plan);
    if (!mounted) return;
    if (installed != null) {
      widget.onToast('已安装 $installed');
      setState(() => _nameEdited = false);
      _refreshDefaultName();
    } else if (manager.error.isNotEmpty) {
      widget.onToast(manager.error);
    }
  }

  VersionEntry? _entryFor(VersionManager manager, String id) {
    for (final VersionEntry entry in manager.entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  static String _errorText(Object error) {
    return error.toString();
  }
}

// ── 页头图标按钮 ───────────────────────────
class _RefreshButton extends StatefulWidget {
  const _RefreshButton({required this.loading, required this.onTap});

  final bool loading;
  final VoidCallback onTap;

  @override
  State<_RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends State<_RefreshButton>
    with SingleTickerProviderStateMixin {
  // 对齐 VersionsPage.qml 的刷新按钮：加载中图标持续旋转
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  bool _hover = false;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    if (widget.loading) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant _RefreshButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.loading && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!widget.loading) {
      _spin.stop();
      _spin.reset();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '刷新版本列表，重新拉取 Mojang 版本清单',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.loading ? null : widget.onTap,
          child: AnimatedScale(
            scale: _pressed ? 0.92 : 1.0,
            duration: AppTheme.animNormal,
            curve: AppTheme.easingType,
            child: AnimatedContainer(
              duration: AppTheme.animFast,
              height: 40,
              padding:
                  const EdgeInsets.symmetric(horizontal: AppTheme.spacingMD),
              decoration: BoxDecoration(
                color: _pressed
                    ? AppColors.primaryDark
                    : (_hover ? AppColors.primaryLight : AppColors.primary),
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  RotationTransition(
                    turns: _spin,
                    child: const AclIcon(
                      name: 'refresh',
                      size: 18,
                      color: AppColors.textOnPrimary,
                    ),
                  ),
                  const SizedBox(width: AppTheme.spacingXS),
                  Text(
                    widget.loading ? '加载中…' : '刷新',
                    style: TextStyle(
                      fontSize: AppTheme.fontSM,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textOnPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── 版本分类 Tab ───────────────────────────
class _CategoryTab extends StatefulWidget {
  const _CategoryTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_CategoryTab> createState() => _CategoryTabState();
}

class _CategoryTabState extends State<_CategoryTab> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1.0,
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          child: AnimatedContainer(
            duration: AppTheme.animFast,
            height: 34,
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.spacingLG,
            ),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.selected
                  ? AppColors.primary
                  : (_hover ? AppColors.cardHover : AppColors.card),
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: AppTheme.fontSM,
                fontWeight: FontWeight.w700,
                color: widget.selected
                    ? AppColors.textOnPrimary
                    : AppColors.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── 版本列表行 ─────────────────────────────
class _DownloadVersionRow extends StatefulWidget {
  const _DownloadVersionRow({
    required this.id,
    required this.type,
    required this.selected,
    required this.installed,
    required this.onTap,
  });

  final String id;
  final String type;
  final bool selected;
  final bool installed;
  final VoidCallback onTap;

  @override
  State<_DownloadVersionRow> createState() => _DownloadVersionRowState();
}

class _DownloadVersionRowState extends State<_DownloadVersionRow> {
  bool _hover = false;
  bool _pressed = false;

  String get _typeLabel {
    switch (widget.type) {
      case 'snapshot':
        return '快照版';
      case 'old_beta':
      case 'old_alpha':
        return '远古版';
      default:
        return '正式版';
    }
  }

  Color get _typeColor {
    switch (widget.type) {
      case 'snapshot':
        return AppColors.badgeSnapshot;
      case 'old_beta':
      case 'old_alpha':
        return AppColors.textMuted;
      default:
        return AppColors.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        // 对齐 VersionsPage.qml 卡片：按下 0.98、悬停 1.01，OutBack 回弹
        child: AnimatedScale(
          scale: _pressed ? 0.98 : (_hover ? 1.01 : 1.0),
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          child: AnimatedContainer(
            duration: AppTheme.animFast,
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingMD),
            decoration: BoxDecoration(
              color: widget.selected
                  ? const Color(0x1F2A9D8F)
                  : (_hover ? AppColors.cardHover : AppColors.card),
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              border: Border.all(
                color: widget.selected ? AppColors.primary : Colors.transparent,
              ),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.id,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppTheme.fontSM,
                      fontWeight:
                          widget.selected ? FontWeight.w700 : FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                if (widget.installed) ...<Widget>[
                  _Tag(text: '已安装', color: AppColors.primary),
                  const SizedBox(width: 6),
                ],
                _Tag(text: _typeLabel, color: _typeColor),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: AppTheme.fontXS,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

// ── 配置面板小组件 ─────────────────────────
class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: AppTheme.fontXS,
        fontWeight: FontWeight.w600,
        color: AppColors.textMuted,
      ),
    );
  }
}

class _LoaderPill extends StatefulWidget {
  const _LoaderPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<_LoaderPill> createState() => _LoaderPillState();
}

class _LoaderPillState extends State<_LoaderPill> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null;
    final Color base = widget.selected ? AppColors.primary : AppColors.surface;
    Color hover = AppColors.primaryLight;
    final Color textColor =
        widget.selected ? AppColors.textOnPrimary : AppColors.textPrimary;

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: widget.onTap,
        // 对齐 LoaderTab.qml 的加载器按钮：按下 0.94 回弹
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1.0,
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          child: AnimatedContainer(
            duration: AppTheme.animFast,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _pressed
                  ? AppColors.primaryDark
                  : (_hover && enabled ? hover : base),
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
              border: Border.all(
                color: _pressed || (_hover && enabled)
                    ? AppColors.primaryLight
                    : (widget.selected
                        ? AppColors.primary
                        : AppColors.cardHover),
              ),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: AppTheme.fontXS,
                fontWeight: FontWeight.w700,
                color: _pressed || (_hover && enabled && !widget.selected)
                    ? AppColors.textOnPrimary
                    : textColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DropItem {
  _DropItem({required this.value, required this.label});

  final String value;
  final String label;
}

class _Dropdown extends StatelessWidget {
  const _Dropdown({
    required this.value,
    required this.items,
    required this.onChanged,
    this.enabled = true,
    this.hint = '',
  });

  final String? value;
  final List<_DropItem> items;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final bool hasValue =
        value != null && items.any((_DropItem item) => item.value == value);
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: enabled ? AppColors.card : AppColors.cardHover,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(color: AppColors.cardHover),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: hasValue ? value : null,
          isExpanded: true,
          isDense: true,
          hint: Text(
            hint,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppTheme.fontSM,
              color: AppColors.textMuted,
            ),
          ),
          icon: Icon(
            Icons.expand_more,
            size: 18,
            color: AppColors.textMuted,
          ),
          items: <DropdownMenuItem<String>>[
            for (final _DropItem item in items)
              DropdownMenuItem<String>(
                value: item.value,
                child: Text(
                  item.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTheme.fontSM,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
          ],
          onChanged: enabled
              ? (String? picked) {
                  if (picked != null) onChanged(picked);
                }
              : null,
        ),
      ),
    );
  }
}

class _InlineLoading extends StatelessWidget {
  const _InlineLoading({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 12,
          height: 12,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: AppTheme.fontXS,
              color: AppColors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppTheme.fontXS,
              color: AppColors.warning,
            ),
          ),
        ),
        TextButton(
          onPressed: onRetry,
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 26),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            '重试',
            style: TextStyle(
              fontSize: AppTheme.fontXS,
              color: AppColors.primary,
            ),
          ),
        ),
      ],
    );
  }
}

class _InstallButton extends StatefulWidget {
  const _InstallButton({
    required this.enabled,
    required this.busy,
    required this.onTap,
  });

  final bool enabled;
  final bool busy;
  final VoidCallback onTap;

  @override
  State<_InstallButton> createState() => _InstallButtonState();
}

class _InstallButtonState extends State<_InstallButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool active = widget.enabled && !widget.busy;
    final bool clickable = active || widget.busy;
    final Color color = !clickable
        ? AppColors.cardHover
        : widget.busy
            ? AppColors.primary
            : (_pressed
                ? AppColors.primaryDark
                : (_hover ? AppColors.primaryLight : AppColors.primary));

    return MouseRegion(
      cursor: active ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: active ? (_) => setState(() => _pressed = true) : null,
        onTapUp: active ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: active ? () => setState(() => _pressed = false) : null,
        onTap: active ? widget.onTap : null,
        // 对齐 VersionsPage.qml 的安装按钮：按下 0.9 回弹
        child: AnimatedScale(
          scale: _pressed ? 0.9 : 1.0,
          duration: AppTheme.animNormal,
          curve: AppTheme.easingType,
          child: AnimatedOpacity(
            duration: AppTheme.animFast,
            opacity: widget.busy ? 0.6 : 1.0,
            child: AnimatedContainer(
              duration: AppTheme.animFast,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (widget.busy) ...<Widget>[
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          AppColors.textOnPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ] else ...<Widget>[
                    AclIcon(
                      name: 'download',
                      size: 18,
                      color: active
                          ? AppColors.textOnPrimary
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    widget.busy ? '正在安装…' : '开始安装',
                    style: TextStyle(
                      fontSize: AppTheme.fontMD,
                      fontWeight: FontWeight.w700,
                      color: clickable
                          ? AppColors.textOnPrimary
                          : AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
