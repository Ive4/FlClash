import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/app_proxy/app_proxy_path.dart';
import 'package:fl_clash/common/app_proxy/desktop_smart_select.dart';
import 'package:fl_clash/common/app_proxy/running_processes.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_proxy_target_picker.dart';
import 'app_proxy_widgets.dart';

export 'app_proxy_manual_sheet.dart' show showManualAppRuleSheet;

Future<List<AppProxyRule>?> showRunningAppsPicker({
  required BuildContext context,
  required Set<String> existingIdentityKeys,
  List<AppProxyRule> existingRules = const [],
  AppProxyMode mode = AppProxyMode.rules,
  int? activeProfileId,
  List<ProfileTargetCatalog> catalogs = const [],
  Future<List<RunningProcessInfo>> Function()? loadProcesses,
  AppProxyTarget? initialTarget,
  bool autoSmartSelect = false,
}) => showFormSheet<List<AppProxyRule>>(
  context: context,
  builder: (_) => _RunningAppsPickerSheet(
    existingIdentityKeys: existingIdentityKeys,
    existingRules: existingRules,
    mode: mode,
    activeProfileId: activeProfileId,
    catalogs: catalogs,
    loadProcesses: loadProcesses,
    initialTarget: initialTarget,
    autoSmartSelect: autoSmartSelect,
  ),
);

Future<List<AppProxyRule>?> showInstalledAppsPicker({
  required BuildContext context,
  required Set<String> existingIdentityKeys,
  AppProxyMode mode = AppProxyMode.rules,
  int? activeProfileId,
  List<ProfileTargetCatalog> catalogs = const [],
}) => showFormSheet<List<AppProxyRule>>(
  context: context,
  builder: (_) => _InstalledAppsPickerSheet(
    existingIdentityKeys: existingIdentityKeys,
    mode: mode,
    activeProfileId: activeProfileId,
    catalogs: catalogs,
  ),
);

String _confirmTooltip(AppLocalizations l, int count) =>
    count == 0 ? l.add : '${l.add} ($count)';

class _PickerListScaffold extends StatelessWidget {
  const _PickerListScaffold({
    required this.title,
    required this.controller,
    required this.selectedCount,
    required this.onSearch,
    required this.onConfirm,
    required this.isLoading,
    required this.isEmpty,
    required this.isSearching,
    required this.loadError,
    required this.slivers,
    this.iconActions = const [],
    this.menuItems = const [],
  });

  final String title;
  final ScrollController controller;
  final int selectedCount;
  final ValueChanged<String> onSearch;
  final VoidCallback onConfirm;
  final bool isLoading;
  final bool isEmpty;
  final bool isSearching;
  final String? loadError;
  final List<Widget> slivers;
  final List<IconButtonData> iconActions;
  final List<PopupMenuItem> menuItems;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return Scaffold(
      title: title,
      searchState: AppBarSearchState(onSearch: onSearch),
      iconActions: iconActions,
      menuItems: menuItems,
      confirmationAction: IconButtonData(
        glyph: AppGlyphs.check,
        tooltip: _confirmTooltip(l, selectedCount),
        onPressed: selectedCount == 0 ? null : onConfirm,
      ),
      body: Builder(
        builder: (context) => NullStatusSwitcher(
          isLoading: isLoading,
          isEmpty: isEmpty,
          isSearching: isSearching,
          nullStatus: NullStatus(
            label: isSearching ? l.appProxyNoMatchingTargets : l.noData,
            illustration: NullStatusIllustration.data,
          ),
          child: CustomScrollView(
            controller: controller,
            slivers: [
              SliverSections(
                bottom: 20,
                banner: loadError == null
                    ? null
                    : ErrorBanner(message: loadError),
                slivers: slivers,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectableAppRow extends StatelessWidget {
  const _SelectableAppRow({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.alreadyAdded,
    required this.selected,
    required this.onToggle,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final bool alreadyAdded;
  final bool selected;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final cs = context.colorScheme;
    return DecorationListItem(
      leading: leading,
      title: TooltipText(
        text: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      subtitle: subtitle == null || subtitle!.isEmpty
          ? null
          : TooltipLabel(subtitle!, maxLines: 1),
      trailing: alreadyAdded
          ? Text(
              l.appProxyAlreadyAdded,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            )
          : Checkbox(value: selected, onChanged: (v) => onToggle(v ?? false)),
      onPressed: alreadyAdded ? null : () => onToggle(!selected),
    );
  }
}

Widget _newRuleOptionsSliver(
  BuildContext context, {
  required AppLocalizations l,
  required bool showTarget,
  required AppProxyTarget target,
  required int? activeProfileId,
  required List<ProfileTargetCatalog> catalogs,
  required VoidCallback onPickTarget,
  required AppProxyRouteMode routeMode,
  required ValueChanged<AppProxyRouteMode> onRouteModeChanged,
  bool showMatchMode = false,
  AppProxyMatchMode? matchMode,
  ValueChanged<AppProxyMatchMode?>? onMatchModeChanged,
}) {
  final rows = <Widget>[
    if (showTarget) ...[
      DecorationListItem(
        title: Text(l.appProxyNewRuleTarget),
        trailing: appProxyChevronValue(
          context,
          appProxyTargetDisplayLabel(
            context,
            target,
            activeProfileId: activeProfileId,
            catalogs: catalogs,
          ),
        ),
        onPressed: onPickTarget,
      ),
      if (target.kind == AppProxyTargetKind.group ||
          target.kind == AppProxyTargetKind.node)
        ListItem<AppProxyRouteMode>.options(
          title: Text(l.appProxyRouteMode),
          options: AppProxyRouteMode.values,
          value: routeMode,
          textBuilder: (mode) => appProxyRouteModeLabel(l, mode),
          onChanged: onRouteModeChanged,
        ),
    ],
    if (showMatchMode && onMatchModeChanged != null)
      ListItem<AppProxyMatchMode?>.options(
        title: Text(l.appProxyMatchMode),
        options: const [
          null,
          AppProxyMatchMode.exactPath,
          AppProxyMatchMode.directoryImage,
          AppProxyMatchMode.processName,
        ],
        value: matchMode,
        textBuilder: (mode) =>
            mode == null ? l.defaultText : appProxyMatchModeLabel(l, mode),
        onChanged: onMatchModeChanged,
      ),
  ];
  return generateSliverSection<Widget>(
    items: rows,
    itemBuilder: (item) => item,
  );
}

class _ProcessCandidate {
  const _ProcessCandidate({
    required this.identityKey,
    required this.name,
    required this.path,
    required this.matchMode,
    required this.suggestedMatchDir,
  });

  final String identityKey;
  final String name;
  final String path;
  final AppProxyMatchMode matchMode;
  final String? suggestedMatchDir;

  AppProxyRule toRule({
    required AppProxyTarget target,
    AppProxyRouteMode routeMode = AppProxyRouteMode.followRules,
    AppProxyMatchMode? matchModeOverride,
  }) {
    if (matchModeOverride == AppProxyMatchMode.processName) {
      final bundle = !isWindowsPath(path) ? macosAppBundleName(path) : null;
      return AppProxyRule(
        id: uniqueId,
        appKey: bundle != null ? '$bundle.app' : name,
        label: bundle ?? name,
        matchMode: AppProxyMatchMode.processName,
        target: target,
        routeMode: routeMode,
      );
    }
    if (matchModeOverride == AppProxyMatchMode.directoryImage) {
      final dir =
          suggestedMatchDir ??
          (path.isNotEmpty ? parentDirectoryOf(path) : null);
      if (dir != null && dir.isNotEmpty) {
        return AppProxyRule(
          id: uniqueId,
          appKey: path.isNotEmpty ? path : name,
          label: name,
          matchMode: AppProxyMatchMode.directoryImage,
          matchDirectory: dir,
          target: target,
          routeMode: routeMode,
        );
      }
      return AppProxyRule(
        id: uniqueId,
        appKey: path.isNotEmpty ? path : name,
        label: name,
        matchMode: path.isNotEmpty
            ? AppProxyMatchMode.exactPath
            : AppProxyMatchMode.processName,
        target: target,
        routeMode: routeMode,
      );
    }
    if (matchModeOverride == AppProxyMatchMode.exactPath) {
      return AppProxyRule(
        id: uniqueId,
        appKey: path.isNotEmpty ? path : name,
        label: name,
        matchMode: path.isNotEmpty
            ? AppProxyMatchMode.exactPath
            : AppProxyMatchMode.processName,
        target: target,
        routeMode: routeMode,
      );
    }
    return AppProxyRule(
      id: uniqueId,
      appKey: path.isNotEmpty ? path : name,
      label: name,
      matchMode: matchMode,
      matchDirectory: matchMode == AppProxyMatchMode.directoryImage
          ? suggestedMatchDir
          : null,
      target: target,
      routeMode: routeMode,
    );
  }
}

_ProcessCandidate? _buildCandidate(String name, String path) {
  final trimmedPath = path.trim();
  final derived = trimmedPath.isNotEmpty ? imageNameOf(trimmedPath) : '';
  final displayName = derived.isNotEmpty ? derived : name.trim();
  if (displayName.isEmpty) return null;
  final suggestedDir = trimmedPath.isNotEmpty
      ? detectSuggestedMatchDir(trimmedPath)
      : null;
  final matchMode = suggestedDir != null
      ? AppProxyMatchMode.directoryImage
      : trimmedPath.isNotEmpty
      ? AppProxyMatchMode.exactPath
      : AppProxyMatchMode.processName;
  final key = ruleIdentityKey(
    AppProxyRule(
      id: '',
      appKey: trimmedPath.isNotEmpty ? trimmedPath : displayName,
      matchMode: matchMode,
      matchDirectory: suggestedDir,
    ),
  );
  return _ProcessCandidate(
    identityKey: key,
    name: displayName,
    path: trimmedPath,
    matchMode: matchMode,
    suggestedMatchDir: suggestedDir,
  );
}

class _RunningAppsPickerSheet extends ConsumerStatefulWidget {
  const _RunningAppsPickerSheet({
    required this.existingIdentityKeys,
    required this.existingRules,
    required this.mode,
    required this.activeProfileId,
    required this.catalogs,
    this.loadProcesses,
    this.initialTarget,
    this.autoSmartSelect = false,
  });

  final Set<String> existingIdentityKeys;
  final List<AppProxyRule> existingRules;
  final AppProxyMode mode;
  final int? activeProfileId;
  final List<ProfileTargetCatalog> catalogs;
  final Future<List<RunningProcessInfo>> Function()? loadProcesses;
  final AppProxyTarget? initialTarget;
  final bool autoSmartSelect;

  @override
  ConsumerState<_RunningAppsPickerSheet> createState() =>
      _RunningAppsPickerSheetState();
}

class _RunningAppsPickerSheetState
    extends ConsumerState<_RunningAppsPickerSheet> {
  late final ScrollController _controller;
  final _selectedKeys = <String>{};
  final _recentCandidates = <_ProcessCandidate>[];
  var _runningCandidates = <_ProcessCandidate>[];
  var _query = SearchQuery('');
  late var _target = widget.initialTarget ?? AppProxyTarget.followTarget;
  var _routeMode = AppProxyRouteMode.followRules;
  AppProxyMatchMode? _matchMode;
  var _didAutoSmartSelect = false;
  var _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
    final seen = <String>{};
    for (final info in ref.read(requestsProvider).list.reversed) {
      final item = _buildCandidate(
        info.metadata.process,
        info.metadata.processPath,
      );
      if (item != null && seen.add(item.identityKey)) {
        _recentCandidates.add(item);
      }
    }
    unawaited(_load());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    if (refresh) setState(() => _loading = true);
    try {
      final items = await (widget.loadProcesses ?? listRunningProcesses)();
      final seen = <String>{for (final r in _recentCandidates) r.identityKey};
      final running = <_ProcessCandidate>[];
      for (final info in items) {
        final item = _buildCandidate(info.name, info.path);
        if (item != null && seen.add(item.identityKey)) running.add(item);
      }
      running.sort(
        (a, b) => compareNatural(a.name.toLowerCase(), b.name.toLowerCase()),
      );
      if (!mounted) return;
      setState(() {
        _runningCandidates = running;
        _loadError = null;
        _loading = false;
        if (widget.autoSmartSelect && !_didAutoSmartSelect) {
          _didAutoSmartSelect = true;
          if (_selectedKeys.isEmpty) {
            _selectedKeys.addAll(_computeSmartSelectedKeys());
          }
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = compactError(error);
        _loading = false;
      });
    }
  }

  Future<void> _pickTarget() async {
    final picked = await showAppProxyTargetPicker(
      context: context,
      current: _target,
      activeProfileId: widget.activeProfileId,
    );
    if (picked != null && mounted) setState(() => _target = picked);
  }

  bool _isAlreadyAdded(_ProcessCandidate item) {
    if (widget.existingIdentityKeys.contains(item.identityKey)) {
      return true;
    }
    if (_matchMode != null) {
      final effectiveRule = item.toRule(
        target: AppProxyTarget.followTarget,
        matchModeOverride: _matchMode,
      );
      if (widget.existingIdentityKeys.contains(
        ruleIdentityKey(effectiveRule),
      )) {
        return true;
      }
    }
    if (widget.existingRules.isEmpty) {
      return false;
    }
    final defaultRule = item.toRule(target: AppProxyTarget.followTarget);
    return widget.existingRules.any(
      (existing) => ruleOverlapsBroader(defaultRule, existing),
    );
  }

  Set<String> _computeSmartSelectedKeys() {
    final selectChina = shouldSmartSelectChina(
      mode: widget.mode,
      target: _target,
    );
    final next = <String>{};
    void collect(List<_ProcessCandidate> items, {required bool fromRecent}) {
      for (final item in items) {
        if (_isAlreadyAdded(item)) continue;
        if (matchesDesktopSmartSelect(
          name: item.name,
          path: item.path,
          matchDirectory: item.suggestedMatchDir,
          fromRecentConnections: fromRecent,
          selectChina: selectChina,
        )) {
          next.add(item.identityKey);
        }
      }
    }

    collect(_recentCandidates, fromRecent: true);
    collect(_runningCandidates, fromRecent: false);
    return next;
  }

  void _applySmartSelect() => setState(
    () => _selectedKeys
      ..clear()
      ..addAll(_computeSmartSelectedKeys()),
  );

  void _toggle(String key, bool selected) => setState(
    () => selected ? _selectedKeys.add(key) : _selectedKeys.remove(key),
  );

  void _handleConfirm() {
    final isBlacklist = widget.mode == AppProxyMode.blacklist;
    final target = isBlacklist ? AppProxyTarget.followTarget : _target;
    final routeMode = isBlacklist ? AppProxyRouteMode.followRules : _routeMode;
    Navigator.of(context).pop([
      for (final item in [..._recentCandidates, ..._runningCandidates])
        if (_selectedKeys.contains(item.identityKey))
          item.toRule(
            target: target,
            routeMode: routeMode,
            matchModeOverride: _matchMode,
          ),
    ]);
  }

  Widget _buildRow(_ProcessCandidate item) => _SelectableAppRow(
    leading: const GlyphIcon(AppGlyphs.computer),
    title: item.name,
    subtitle: item.path.isEmpty ? null : item.path,
    alreadyAdded: _isAlreadyAdded(item),
    selected: _selectedKeys.contains(item.identityKey),
    onToggle: (value) => _toggle(item.identityKey, value),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final catalogs =
        ref.watch(appProxyCatalogsProvider).value ?? widget.catalogs;
    Iterable<String?> fields(_ProcessCandidate item) => [
      item.name,
      item.path,
      item.suggestedMatchDir,
    ];
    final recent = _recentCandidates.whereMatches(_query, fields).toList();
    final running = _runningCandidates.whereMatches(_query, fields).toList();
    final hasAny = recent.isNotEmpty || running.isNotEmpty;
    return _PickerListScaffold(
      title: l.appProxyAddFromRunning,
      controller: _controller,
      selectedCount: _selectedKeys.length,
      onSearch: (v) => setState(() => _query = SearchQuery(v)),
      onConfirm: _handleConfirm,
      isLoading: _loading && !hasAny,
      isEmpty: !hasAny && _loadError == null,
      isSearching: _query.isNotEmpty,
      loadError: _loadError,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.sparkle,
          tooltip: l.intelligentSelected,
          onPressed: _loading && !hasAny ? null : _applySmartSelect,
        ),
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: l.appProxyRefreshList,
          isLoading: _loading && hasAny,
          onPressed: _loading ? null : () => _load(refresh: true),
        ),
      ],
      slivers: [
        _newRuleOptionsSliver(
          context,
          l: l,
          showTarget: widget.mode != AppProxyMode.blacklist,
          target: _target,
          activeProfileId: widget.activeProfileId,
          catalogs: catalogs,
          onPickTarget: _pickTarget,
          routeMode: _routeMode,
          onRouteModeChanged: (v) => setState(() => _routeMode = v),
          showMatchMode: true,
          matchMode: _matchMode,
          onMatchModeChanged: (v) => setState(() => _matchMode = v),
        ),
        if (recent.isNotEmpty)
          generateSliverSection<_ProcessCandidate>(
            title: l.appProxyRecentConnections,
            items: recent,
            last: running.isEmpty,
            itemBuilder: _buildRow,
          ),
        if (running.isNotEmpty)
          generateSliverSection<_ProcessCandidate>(
            title: l.appProxyAddFromRunning,
            items: running,
            last: true,
            itemBuilder: _buildRow,
          ),
      ],
    );
  }
}

class _InstalledAppsPickerSheet extends ConsumerStatefulWidget {
  const _InstalledAppsPickerSheet({
    required this.existingIdentityKeys,
    required this.mode,
    required this.activeProfileId,
    required this.catalogs,
  });

  final Set<String> existingIdentityKeys;
  final AppProxyMode mode;
  final int? activeProfileId;
  final List<ProfileTargetCatalog> catalogs;

  @override
  ConsumerState<_InstalledAppsPickerSheet> createState() =>
      _InstalledAppsPickerSheetState();
}

class _InstalledAppsPickerSheetState
    extends ConsumerState<_InstalledAppsPickerSheet> {
  late final ScrollController _controller;
  final _selectedPackages = <String>{};
  var _query = SearchQuery('');
  var _target = AppProxyTarget.followTarget;
  var _routeMode = AppProxyRouteMode.followRules;
  var _showSystemApps = false;
  late bool _loading;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
    _loading = ref.read(packagesProvider).isEmpty;
    if (_loading) unawaited(_loadPackages());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadPackages() async {
    try {
      await ref.read(systemActionProvider.notifier).getPackages();
      if (!mounted) return;
      setState(() {
        _loadError = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = compactError(error);
        _loading = false;
      });
    }
  }

  Future<void> _pickTarget() async {
    final picked = await showAppProxyTargetPicker(
      context: context,
      current: _target,
      activeProfileId: widget.activeProfileId,
    );
    if (picked != null && mounted) setState(() => _target = picked);
  }

  void _toggle(String packageName, bool selected) => setState(
    () => selected
        ? _selectedPackages.add(packageName)
        : _selectedPackages.remove(packageName),
  );

  void _handleConfirm(List<Package> allPackages) {
    final isBlacklist = widget.mode == AppProxyMode.blacklist;
    final target = isBlacklist ? AppProxyTarget.followTarget : _target;
    final routeMode = isBlacklist ? AppProxyRouteMode.followRules : _routeMode;
    Navigator.of(context).pop([
      for (final pkg in allPackages)
        if (_selectedPackages.contains(pkg.packageName))
          AppProxyRule(
            id: uniqueId,
            appKey: pkg.packageName,
            label: pkg.label,
            matchMode: AppProxyMatchMode.packageName,
            target: target,
            routeMode: routeMode,
          ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final allPackages = ref.watch(packagesProvider);
    final catalogs =
        ref.watch(appProxyCatalogsProvider).value ?? widget.catalogs;
    final visible =
        allPackages
            .where((pkg) => _showSystemApps || !pkg.system)
            .whereMatches(_query, (pkg) => [pkg.label, pkg.packageName])
            .toList()
          ..sort(
            (a, b) =>
                compareNatural(a.label.toLowerCase(), b.label.toLowerCase()),
          );
    return _PickerListScaffold(
      title: l.appProxyChooseInstalledApps,
      controller: _controller,
      selectedCount: _selectedPackages.length,
      onSearch: (v) => setState(() => _query = SearchQuery(v)),
      onConfirm: () => _handleConfirm(allPackages),
      isLoading: _loading && allPackages.isEmpty,
      isEmpty: allPackages.isEmpty && _loadError == null,
      isSearching: _query.isNotEmpty,
      loadError: _loadError,
      menuItems: [
        PopupMenuItem(
          label: l.appProxyShowSystemApps,
          checked: _showSystemApps,
          keepsOpen: true,
          onPressed: () => setState(() => _showSystemApps = !_showSystemApps),
        ),
      ],
      slivers: [
        if (widget.mode != AppProxyMode.blacklist)
          _newRuleOptionsSliver(
            context,
            l: l,
            showTarget: true,
            target: _target,
            activeProfileId: widget.activeProfileId,
            catalogs: catalogs,
            onPickTarget: _pickTarget,
            routeMode: _routeMode,
            onRouteModeChanged: (v) => setState(() => _routeMode = v),
          ),
        if (visible.isNotEmpty)
          generateSliverSection<Package>(
            items: visible,
            last: true,
            itemBuilder: (pkg) {
              final key = ruleIdentityKey(
                AppProxyRule(
                  id: '',
                  appKey: pkg.packageName,
                  matchMode: AppProxyMatchMode.packageName,
                ),
              );
              return _SelectableAppRow(
                leading: PackageIcon(packageName: pkg.packageName, size: 40),
                title: pkg.label,
                subtitle: pkg.packageName,
                alreadyAdded: widget.existingIdentityKeys.contains(key),
                selected: _selectedPackages.contains(pkg.packageName),
                onToggle: (v) => _toggle(pkg.packageName, v),
              );
            },
          )
        else
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  l.appProxyNoMatchingTargets,
                  style: AppTextStyle.subheadline
                      .of(context)
                      .copyWith(color: context.colorScheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
