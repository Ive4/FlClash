import 'dart:async';

import 'package:fl_clash/common/app_proxy/app_proxy_path.dart';
import 'package:fl_clash/common/app_proxy/running_processes.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/app_proxy.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_proxy_pickers.dart';
import 'app_proxy_rule_row.dart';
import 'app_proxy_rule_sheet.dart';
import 'app_proxy_settings_sheet.dart';
import 'app_proxy_target_picker.dart';
import 'app_proxy_widgets.dart';

enum _RuleFilter { all, proxy, direct, reject, missing }

typedef _ViewCtx = ({
  AppProxyProps props,
  int? activeProfileId,
  int? scopeId,
  List<ProfileTargetCatalog> catalogs,
});

class AppProxyEntry extends ConsumerWidget {
  const AppProxyEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final props = ref.watch(appProxySettingProvider);
    final activeId = ref.watch(currentProfileIdProvider);
    final count = props
        .effectiveRulesFor(profileId: activeId, isAndroid: system.isAndroid)
        .where((r) => r.enabled)
        .length;
    final countText = l.appProxyRuleCount(count);
    final status = switch (props.mode) {
      AppProxyMode.off => l.appProxyOff,
      AppProxyMode.rules => count == 0 ? l.rules : countText,
      AppProxyMode.whitelist =>
        count == 0
            ? l.appProxyWhitelist
            : '${l.appProxyWhitelist} · $countText',
      AppProxyMode.blacklist =>
        count == 0
            ? l.appProxyBlacklist
            : '${l.appProxyBlacklist} · $countText',
    };
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.appsList),
      title: Text(l.appProxy),
      trailing: appProxyChevronValue(context, status),
      widget: const AppProxyView(),
    );
  }
}

class AppProxyView extends ConsumerStatefulWidget {
  const AppProxyView({super.key, this.isAndroid, this.loadProcesses});

  final bool? isAndroid;
  final Future<List<RunningProcessInfo>> Function()? loadProcesses;

  @override
  ConsumerState<AppProxyView> createState() => _AppProxyViewState();
}

class _AppProxyViewState extends ConsumerState<AppProxyView> {
  late final ScrollController _controller;
  AppProxyProps? _optimistic;
  AppProxyProps? _queued;
  int? _scopeProfileId;
  _RuleFilter _filter = _RuleFilter.all;
  String _query = '';
  bool _saving = false;
  String? _saveError;

  bool get _isAndroid => widget.isAndroid ?? system.isAndroid;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int? _scopeOf(int? activeId) =>
      activeId != null && _scopeProfileId == activeId ? activeId : null;

  List<AppProxyRule> _platformRules(AppProxyScope scope) => [
    for (final r in scope.rules)
      if (_isAndroid == (r.matchMode == AppProxyMatchMode.packageName)) r,
  ];

  void _commit(AppProxyProps next) {
    setState(() {
      _optimistic = next;
      _saveError = null;
    });
    if (_saving) {
      _queued = next;
      return;
    }
    unawaited(_flushSave(next));
  }

  Future<void> _flushSave(AppProxyProps initial) async {
    setState(() => _saving = true);
    AppProxyProps? target = initial;
    while (target != null) {
      _queued = null;
      var ok = false;
      try {
        ok = await ref.read(appProxyActionProvider.notifier).save(target);
      } catch (_) {
        ok = false;
      }
      final next = _queued;
      if (next != null) {
        target = next;
        continue;
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (ok) {
          _optimistic = null;
          _saveError = null;
        } else {
          _optimistic = target;
          _saveError = context.appLocalizations.appProxySaveFailed;
        }
      });
      target = null;
    }
  }

  void _updateScope(_ViewCtx ctx, AppProxyScope Function(AppProxyScope s) fn) =>
      _commit(
        ctx.props.withScope(ctx.scopeId, fn(ctx.props.scopeOf(ctx.scopeId))),
      );

  void _updateRule(
    _ViewCtx ctx,
    String ruleId,
    AppProxyRule Function(AppProxyRule rule) fn,
  ) => _updateScope(ctx, (scope) {
    final next = List<AppProxyRule>.of(scope.rules);
    final idx = next.indexWhere((r) => r.id == ruleId);
    if (idx < 0) return scope;
    next[idx] = fn(next[idx]);
    return scope.copyWith(rules: next);
  });

  void _deleteRule(_ViewCtx ctx, String ruleId) => _updateScope(ctx, (scope) {
    final next = List<AppProxyRule>.of(scope.rules)
      ..removeWhere((r) => r.id == ruleId);
    return scope.copyWith(rules: next);
  });

  void _appendRules(_ViewCtx ctx, List<AppProxyRule> incoming) {
    if (incoming.isEmpty) return;
    _updateScope(ctx, (scope) {
      final seen = {for (final r in scope.rules) ruleIdentityKey(r)};
      return scope.copyWith(
        rules: [
          ...scope.rules,
          for (final r in incoming)
            if (seen.add(ruleIdentityKey(r))) r,
        ],
      );
    });
  }

  Future<void> _addApps(_ViewCtx ctx, {bool smartSelect = false}) async {
    final existingRules = _platformRules(ctx.props.scopeOf(ctx.scopeId));
    final existing = {for (final r in existingRules) ruleIdentityKey(r)};
    final added = _isAndroid
        ? await showInstalledAppsPicker(
            context: context,
            existingIdentityKeys: existing,
            mode: ctx.props.mode,
            activeProfileId: ctx.activeProfileId,
            catalogs: ctx.catalogs,
          )
        : await showRunningAppsPicker(
            context: context,
            existingIdentityKeys: existing,
            existingRules: existingRules,
            mode: ctx.props.mode,
            activeProfileId: ctx.activeProfileId,
            catalogs: ctx.catalogs,
            loadProcesses: widget.loadProcesses,
            initialTarget: smartSelect && ctx.props.mode == AppProxyMode.rules
                ? AppProxyTarget.directTarget
                : null,
            autoSmartSelect: smartSelect,
          );
    if (added != null && mounted) _appendRules(ctx, added);
  }

  Future<void> _addManual(_ViewCtx ctx) async {
    final rule = await showManualAppRuleSheet(
      context: context,
      isAndroid: _isAndroid,
      mode: ctx.props.mode,
      activeProfileId: ctx.activeProfileId,
      catalogs: ctx.catalogs,
    );
    if (rule != null && mounted) _appendRules(ctx, [rule]);
  }

  Future<void> _chooseExecutable(_ViewCtx ctx) async {
    final path = (await picker.pickerFile())?.path;
    if (path == null || path.isEmpty || !mounted) return;
    final suggested = detectSuggestedMatchDir(path);
    final rule = await showManualAppRuleSheet(
      context: context,
      isAndroid: false,
      mode: ctx.props.mode,
      activeProfileId: ctx.activeProfileId,
      catalogs: ctx.catalogs,
      initialAppKey: path,
      initialMatchMode: suggested != null
          ? AppProxyMatchMode.directoryImage
          : AppProxyMatchMode.exactPath,
    );
    if (rule == null || !mounted) return;
    final fixed =
        rule.matchMode == AppProxyMatchMode.directoryImage &&
            (rule.matchDirectory?.trim().isEmpty ?? true) &&
            suggested != null
        ? rule.copyWith(matchDirectory: suggested)
        : rule;
    _appendRules(ctx, [fixed]);
  }

  Future<void> _pickRuleTarget(_ViewCtx ctx, AppProxyRule rule) async {
    final picked = await showAppProxyTargetPicker(
      context: context,
      current: rule.target,
      activeProfileId: ctx.activeProfileId,
      hasUnsavedChanges: _saving,
    );
    if (picked == null || !mounted) return;
    _updateRule(ctx, rule.id, (r) => r.copyWith(target: picked));
  }

  Future<void> _editRule(_ViewCtx ctx, AppProxyRule rule) async {
    final res = await showAppProxyRuleSheet(
      context: context,
      rule: rule,
      activeProfileId: ctx.activeProfileId,
      isAndroid: _isAndroid,
      catalogs: ctx.catalogs,
      mode: ctx.props.mode,
      hasUnsavedChanges: _saving,
    );
    if (res == null || !mounted) return;
    if (res.deleted) {
      _deleteRule(ctx, rule.id);
    } else if (res.rule case final updated?) {
      _updateRule(ctx, rule.id, (_) => updated);
    }
  }

  bool _hasMissing(AppProxyRule rule, _ViewCtx ctx) =>
      ctx.props.mode != AppProxyMode.blacklist &&
      (isAppProxyTargetMissing(
            rule.target,
            activeProfileId: ctx.activeProfileId,
            catalogs: ctx.catalogs,
          ) ||
          rule.customRules.any(
            (c) =>
                c.enabled &&
                isAppProxyTargetMissing(
                  c.target,
                  activeProfileId: ctx.activeProfileId,
                  catalogs: ctx.catalogs,
                ),
          ));

  List<AppProxyRule> _filterRules(
    BuildContext context,
    List<AppProxyRule> rules,
    _ViewCtx ctx,
  ) {
    final q = _query.trim().toLowerCase();
    bool match(AppProxyRule r) => switch (_filter) {
      _RuleFilter.all => true,
      _RuleFilter.missing => _hasMissing(r, ctx),
      _ when ctx.props.mode == AppProxyMode.blacklist =>
        _filter == _RuleFilter.direct,
      _ => switch (r.target.kind) {
        AppProxyTargetKind.direct => _filter == _RuleFilter.direct,
        AppProxyTargetKind.reject => _filter == _RuleFilter.reject,
        _ => _filter == _RuleFilter.proxy,
      },
    };
    return [
      for (final r in rules)
        if (match(r) &&
            (q.isEmpty ||
                r.label.toLowerCase().contains(q) ||
                (r.matchMode == AppProxyMatchMode.processName
                        ? imageNameOf(r.appKey)
                        : r.appKey)
                    .toLowerCase()
                    .contains(q) ||
                (r.matchMode == AppProxyMatchMode.directoryImage &&
                    (r.matchDirectory?.toLowerCase().contains(q) ?? false)) ||
                appProxyTargetDisplayLabel(
                  context,
                  r.target,
                  activeProfileId: ctx.activeProfileId,
                  catalogs: ctx.catalogs,
                ).toLowerCase().contains(q)))
          r,
    ];
  }

  String _filterLabel(AppLocalizations l, _RuleFilter filter) =>
      switch (filter) {
        _RuleFilter.all => l.appProxyAll,
        _RuleFilter.proxy => l.appProxyProxy,
        _RuleFilter.direct => l.direct,
        _RuleFilter.reject => l.appProxyReject,
        _RuleFilter.missing => l.appProxyMissingBadge,
      };

  Widget _buildSaveErrorNotice(AppLocalizations l, AppProxyProps props) {
    final error = _saveError;
    if (error == null) return const SizedBox.shrink();
    return appProxyInlineNotice(
      context,
      glyph: AppGlyphs.error,
      message: error,
      error: true,
      trailing: TonalButton(
        size: TonalButtonSize.compact,
        label: l.retry,
        onPressed: _saving ? null : () => _commit(_optimistic ?? props),
      ),
    );
  }

  Widget _buildOffSliver(
    AppLocalizations l,
    double side,
    double bottom,
    AppProxyProps props,
    int ruleCount,
  ) => SliverFillRemaining(
    hasScrollBody: false,
    child: Padding(
      padding: EdgeInsets.fromLTRB(side, 12, side, bottom),
      child: NullStatus(
        illustration: NullStatusIllustration.apps,
        label: l.appProxyOff,
        description: ruleCount == 0
            ? l.appProxyOffDesc
            : '${l.appProxyOffDesc}\n${l.appProxyRuleCount(ruleCount)}',
        action: TonalButton(
          size: TonalButtonSize.bar,
          glyph: AppGlyphs.toggleOn,
          label: l.appProxyEnableRulesMode,
          onPressed: () => _commit(props.copyWith(mode: AppProxyMode.rules)),
        ),
      ),
    ),
  );

  Future<void> _openSettings(_ViewCtx ctx) => showAppProxySettingsSheet(
    context: context,
    initialMode: ctx.props.mode,
    activeProfileId: ctx.activeProfileId,
    initialScopeId: ctx.scopeId,
    globalDefaultOutbound: ctx.props.globalScope.defaultOutbound,
    profileDefaultOutbound: ctx.activeProfileId == null
        ? null
        : ctx.props.scopeOf(ctx.activeProfileId).defaultOutbound,
    catalogs: ctx.catalogs,
    hasUnsavedChanges: _saving,
    onModeChanged: (mode) {
      final saved = ref.read(appProxySettingProvider);
      final base = _optimistic ?? saved;
      if (mode == base.mode) return;
      _commit(base.copyWith(mode: mode));
    },
    onScopeChanged: (id) => setState(() => _scopeProfileId = id),
    onDefaultOutboundChanged: (scopeId, next) {
      final saved = ref.read(appProxySettingProvider);
      final base = _optimistic ?? saved;
      _commit(
        base.withScope(
          scopeId,
          base.scopeOf(scopeId).copyWith(defaultOutbound: next),
        ),
      );
    },
  );

  Widget _buildActiveSettingsSummary(
    AppLocalizations l,
    _ViewCtx ctx,
    AppProxyDefaultOutbound current,
  ) {
    final hasCustomMode =
        ctx.props.mode == AppProxyMode.whitelist ||
        ctx.props.mode == AppProxyMode.blacklist;
    final hasCustomScope = ctx.scopeId != null;
    final hasCustomDefault =
        ctx.props.mode == AppProxyMode.rules &&
        current.target.kind != AppProxyTargetKind.follow;
    if (!hasCustomMode && !hasCustomScope && !hasCustomDefault) {
      return const SizedBox.shrink();
    }
    final colors = context.colorScheme;
    final defaultMissing =
        hasCustomDefault &&
        isAppProxyTargetMissing(
          current.target,
          activeProfileId: ctx.activeProfileId,
          catalogs: ctx.catalogs,
        );
    final parts = <String>[
      if (hasCustomMode) appProxyModeLabel(l, ctx.props.mode),
      if (hasCustomScope) l.appProxySubscriptionScope,
      if (hasCustomDefault) ...[
        () {
          final targetText = appProxyTargetDisplayLabel(
            context,
            current.target,
            activeProfileId: ctx.activeProfileId,
            catalogs: ctx.catalogs,
          );
          return '${l.appProxyDefaultOutbound}: $targetText';
        }(),
        if (isAppProxyProfileTarget(current.target) &&
            current.routeMode == AppProxyRouteMode.forceOutbound)
          l.appProxyForceOutbound,
      ],
    ];
    final fg = defaultMissing ? colors.error : colors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PressSurface(
        fill: colors.surfaceContainerHigh,
        shape: AppShape.xl,
        inkColor: fg,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        onPressed: () => _openSettings(ctx),
        child: Row(
          spacing: 8,
          children: [
            GlyphIcon(AppGlyphs.settings, size: 16, color: fg),
            Expanded(
              child: Text(
                parts.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.footnote.of(context).copyWith(color: fg),
              ),
            ),
            GlyphIcon(
              AppGlyphs.chevronForward,
              size: 16,
              color: colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRulesHeader(
    AppLocalizations l,
    AppProxyProps props,
    int totalCount,
    int missingCount,
  ) {
    final showFilter =
        (props.mode != AppProxyMode.blacklist && totalCount > 0) ||
        missingCount > 0 ||
        _filter != _RuleFilter.all;
    final options = [
      _RuleFilter.all,
      _RuleFilter.proxy,
      _RuleFilter.direct,
      _RuleFilter.reject,
      if (missingCount > 0 || _filter == _RuleFilter.missing)
        _RuleFilter.missing,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListHeader(
          title: l.appProxyRuleCount(totalCount),
          actions: [
            if (showFilter)
              IconButtonData(
                glyph: AppGlyphs.filter,
                tooltip: l.filter,
                isSelected: _filter != _RuleFilter.all,
                onPressed: null,
                menuItems: () => [
                  for (final option in options)
                    PopupMenuItem(
                      label: _filterLabel(l, option),
                      checked: _filter == option,
                      onPressed: () => setState(() => _filter = option),
                    ),
                ],
              ),
          ],
        ),
        if (_filter != _RuleFilter.all)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Chip(
              label: _filterLabel(l, _filter),
              onDeleted: () => setState(() => _filter = _RuleFilter.all),
            ),
          ),
      ],
    );
  }

  Widget _buildRulesSliver(
    BuildContext context,
    double side,
    double bottom,
    _ViewCtx ctx,
    List<AppProxyRule> scopedRules,
    List<AppProxyRule> filtered,
  ) {
    final l = context.appLocalizations;
    if (filtered.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(side, 12, side, bottom),
          child: scopedRules.isEmpty
              ? NullStatus(
                  illustration: NullStatusIllustration.apps,
                  label: l.appProxyEmptyRules,
                  action: TonalButton(
                    size: TonalButtonSize.bar,
                    glyph: AppGlyphs.add,
                    label: _isAndroid
                        ? l.appProxyChooseInstalledApps
                        : l.appProxyAddFromRunning,
                    onPressed: () => _addApps(ctx),
                  ),
                )
              : NullStatus(
                  illustration: NullStatusIllustration.data,
                  label: l.appProxyNoMatchingTargets,
                ),
        ),
      );
    }
    final prefixes = ref.watch(activeSynthesizedSubPrefixesProvider);
    final liveNames = ref.watch(liveAppProxyNamesProvider);
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(side, 0, side, bottom),
      sliver: SliverPrismList(
        itemCount: filtered.length,
        itemBuilder: (_, index) {
          final rule = filtered[index];
          final runtimeName = ctx.props.mode == AppProxyMode.blacklist
              ? null
              : resolveRuntimeProxyName(
                  rule.target,
                  activeProfileId: ctx.activeProfileId,
                  activePrefixes: prefixes,
                  liveProxyNames: liveNames,
                );
          return ItemPositionProvider(
            position: ItemPosition.get(index, filtered.length),
            child: AppProxyRuleRow(
              rule: rule,
              mode: ctx.props.mode,
              isAndroid: _isAndroid,
              activeProfileId: ctx.activeProfileId,
              catalogs: ctx.catalogs,
              runtimeName: runtimeName,
              onToggle: (v) =>
                  _updateRule(ctx, rule.id, (r) => r.copyWith(enabled: v)),
              onQuickTarget: (t) =>
                  _updateRule(ctx, rule.id, (r) => r.copyWith(target: t)),
              onPickTarget: () => _pickRuleTarget(ctx, rule),
              onTestDelay: runtimeName == null
                  ? null
                  : () => unawaited(
                      ref
                          .read(appProxyActionProvider.notifier)
                          .testTargetDelay(runtimeName)
                          .catchError((Object _) {}),
                    ),
              onDelete: () => _deleteRule(ctx, rule.id),
              onTap: () => _editRule(ctx, rule),
            ),
          );
        },
      ),
    );
  }

  IconButtonData _buildPrimaryAction(AppLocalizations l, _ViewCtx ctx) {
    if (_isAndroid) {
      return IconButtonData(
        glyph: AppGlyphs.add,
        tooltip: l.appProxyChooseInstalledApps,
        onPressed: () => _addApps(ctx),
      );
    }
    return IconButtonData(
      glyph: AppGlyphs.add,
      tooltip: l.appProxyAddRule,
      onPressed: null,
      menuItems: () => [
        PopupMenuItem(
          glyph: AppGlyphs.appsList,
          label: l.appProxyAddFromRunning,
          onPressed: () => _addApps(ctx),
        ),
        PopupMenuItem(
          glyph: AppGlyphs.sparkle,
          label: l.intelligentSelected,
          onPressed: () => _addApps(ctx, smartSelect: true),
        ),
        PopupMenuItem(
          glyph: AppGlyphs.layers,
          label: l.appProxyChooseExecutable,
          onPressed: () => _chooseExecutable(ctx),
        ),
        PopupMenuItem(
          glyph: AppGlyphs.edit,
          label: l.appProxyAddManually,
          onPressed: () => _addManual(ctx),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final savedProps = ref.watch(appProxySettingProvider);
    final props = _optimistic ?? savedProps;
    final activeId = ref.watch(currentProfileIdProvider);
    final catalogsAsync = ref.watch(appProxyCatalogsProvider);
    final ctx = (
      props: props,
      activeProfileId: activeId,
      scopeId: _scopeOf(activeId),
      catalogs: catalogsAsync.value ?? const <ProfileTargetCatalog>[],
    );
    final scope = props.scopeOf(ctx.scopeId);
    final scopedRules = _platformRules(scope);
    final catalogError = catalogsAsync.hasError
        ? compactError(catalogsAsync.error!)
        : null;
    final filtered = _filterRules(context, scopedRules, ctx);
    final missingCount = scopedRules
        .where((r) => r.enabled && _hasMissing(r, ctx))
        .length;
    final hasCustomSettings =
        props.mode != AppProxyMode.off &&
        (props.mode != AppProxyMode.rules ||
            ctx.scopeId != null ||
            scope.defaultOutbound.target.kind != AppProxyTargetKind.follow);
    return Scaffold(
      title: l.appProxy,
      isLoading: _saving,
      searchState: AppBarSearchState(
        onSearch: (query) => setState(() => _query = query),
      ),
      primaryAction: _buildPrimaryAction(l, ctx),
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.settings,
          tooltip: l.settings,
          isSelected: hasCustomSettings,
          onPressed: () => _openSettings(ctx),
        ),
      ],
      menuItems: _isAndroid
          ? [
              PopupMenuItem(
                glyph: AppGlyphs.edit,
                label: l.appProxyAddManually,
                onPressed: () => _addManual(ctx),
              ),
            ]
          : const [],
      body: Builder(
        builder: (context) {
          final side = context.listInsets.margin;
          final bottom = 24 + context.bottomInset;
          return Scrollbar(
            controller: _controller,
            child: CustomScrollView(
              controller: _controller,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    side,
                    context.contentTopPadding,
                    side,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (props.mode == AppProxyMode.off)
                          _buildSaveErrorNotice(l, props)
                        else ...[
                          AppProxyDiagnostics(
                            isAndroid: _isAndroid,
                            saveError: _saveError,
                            saving: _saving,
                            onRetrySave: () => _commit(_optimistic ?? props),
                            catalogError: catalogError,
                            missingCount: missingCount,
                            onFilterMissing: () =>
                                setState(() => _filter = _RuleFilter.missing),
                          ),
                          _buildActiveSettingsSummary(
                            l,
                            ctx,
                            scope.defaultOutbound,
                          ),
                          _buildRulesHeader(
                            l,
                            props,
                            scopedRules.length,
                            missingCount,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (props.mode == AppProxyMode.off)
                  _buildOffSliver(l, side, bottom, props, scopedRules.length)
                else
                  _buildRulesSliver(
                    context,
                    side,
                    bottom,
                    ctx,
                    scopedRules,
                    filtered,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
