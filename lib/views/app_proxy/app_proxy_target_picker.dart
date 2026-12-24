import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<AppProxyTarget?> showAppProxyTargetPicker({
  required BuildContext context,
  required AppProxyTarget current,
  required int? activeProfileId,
  bool allowFollow = true,
  bool allowProfile = true,
  bool hasUnsavedChanges = false,
}) => showFormSheet<AppProxyTarget>(
  context: context,
  builder: (_) => _AppProxyTargetPickerSheet(
    current: current,
    activeProfileId: activeProfileId,
    allowFollow: allowFollow,
    allowProfile: allowProfile,
    hasUnsavedChanges: hasUnsavedChanges,
  ),
);

String appProxyTargetDisplayLabel(
  BuildContext context,
  AppProxyTarget target, {
  required int? activeProfileId,
  required List<ProfileTargetCatalog> catalogs,
}) {
  final l = context.appLocalizations;
  return switch (target.kind) {
    AppProxyTargetKind.follow => l.appProxyFollowPrimary,
    AppProxyTargetKind.direct => l.direct,
    AppProxyTargetKind.reject => l.appProxyReject,
    AppProxyTargetKind.profile => _profileDisplayLabel(target, catalogs),
    AppProxyTargetKind.group || AppProxyTargetKind.node =>
      target.isCrossSubscription(activeProfileId)
          ? _crossSubDisplayLabel(target, catalogs)
          : target.name,
  };
}

bool isAppProxyTargetMissing(
  AppProxyTarget target, {
  required int? activeProfileId,
  required List<ProfileTargetCatalog> catalogs,
}) {
  switch (target.kind) {
    case AppProxyTargetKind.follow:
    case AppProxyTargetKind.direct:
    case AppProxyTargetKind.reject:
      return false;
    case AppProxyTargetKind.profile:
      return target.profileId == null ||
          _findCatalog(catalogs, target.profileId) == null;
    case AppProxyTargetKind.group:
      final catalog = _findCatalog(
        catalogs,
        target.profileId ?? activeProfileId,
      );
      if (catalog == null) return true;
      return catalog.loadError == null &&
          !catalog.groups.containsKey(target.name);
    case AppProxyTargetKind.node:
      final catalog = _findCatalog(
        catalogs,
        target.profileId ?? activeProfileId,
      );
      if (catalog == null) return true;
      if (catalog.loadError != null) return false;
      final node = catalog.nodes[target.name];
      return node == null ||
          (target.fingerprint.isNotEmpty &&
              node.fingerprint != target.fingerprint);
  }
}

ProfileTargetCatalog? _findCatalog(
  List<ProfileTargetCatalog> catalogs,
  int? profileId,
) {
  if (profileId == null) return null;
  for (final catalog in catalogs) {
    if (catalog.profileId == profileId) return catalog;
  }
  return null;
}

String _catalogLabel(ProfileTargetCatalog catalog) =>
    catalog.label.isNotEmpty ? catalog.label : '#${catalog.profileId}';

String _profileDisplayLabel(
  AppProxyTarget target,
  List<ProfileTargetCatalog> catalogs,
) {
  final catalog = _findCatalog(catalogs, target.profileId);
  if (catalog != null && catalog.label.isNotEmpty) return catalog.label;
  return target.name.isNotEmpty ? target.name : '#${target.profileId ?? ''}';
}

String _crossSubDisplayLabel(
  AppProxyTarget target,
  List<ProfileTargetCatalog> catalogs,
) {
  final catalog = _findCatalog(catalogs, target.profileId);
  return catalog != null && catalog.label.isNotEmpty
      ? '${catalog.label} · ${target.name}'
      : target.name;
}

bool _targetsMatch(
  AppProxyTarget current,
  AppProxyTarget candidate,
  int? activeProfileId,
) {
  if (current.kind != candidate.kind) return false;
  return switch (candidate.kind) {
    AppProxyTargetKind.follow ||
    AppProxyTargetKind.direct ||
    AppProxyTargetKind.reject => true,
    AppProxyTargetKind.profile => current.profileId == candidate.profileId,
    AppProxyTargetKind.group || AppProxyTargetKind.node =>
      (current.profileId ?? activeProfileId) ==
              (candidate.profileId ?? activeProfileId) &&
          current.name == candidate.name,
  };
}

class _TargetItem {
  const _TargetItem({
    required this.target,
    required this.title,
    this.subtitle,
    this.runtimeName,
  });

  final AppProxyTarget target;
  final String title;
  final String? subtitle;
  final String? runtimeName;
}

class _TargetSection {
  const _TargetSection({
    required this.title,
    required this.items,
    this.footer,
    this.errorText,
    this.batchTestNames = const [],
  });

  final String? title;
  final List<_TargetItem> items;
  final String? footer;
  final String? errorText;
  final List<String> batchTestNames;

  bool get isEmpty => items.isEmpty && errorText == null;
}

class _AppProxyTargetPickerSheet extends ConsumerStatefulWidget {
  const _AppProxyTargetPickerSheet({
    required this.current,
    required this.activeProfileId,
    required this.allowFollow,
    required this.allowProfile,
    required this.hasUnsavedChanges,
  });

  final AppProxyTarget current;
  final int? activeProfileId;
  final bool allowFollow;
  final bool allowProfile;
  final bool hasUnsavedChanges;

  @override
  ConsumerState<_AppProxyTargetPickerSheet> createState() =>
      _AppProxyTargetPickerSheetState();
}

class _AppProxyTargetPickerSheetState
    extends ConsumerState<_AppProxyTargetPickerSheet> {
  late final ScrollController _controller;
  int? _selectedProfileId;
  var _query = SearchQuery('');

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
    _selectedProfileId = widget.current.profileId ?? widget.activeProfileId;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleSearch(String value) =>
      setState(() => _query = SearchQuery(value));

  void _handleSelect(AppProxyTarget target) =>
      Navigator.of(context).pop(target);

  void _handleTestBatch(List<String> runtimeNames) => unawaited(
    ref
        .read(appProxyActionProvider.notifier)
        .testTargetsDelay(runtimeNames)
        .catchError((Object _) {}),
  );

  List<ProfileTargetCatalog> _orderedCatalogs(
    List<ProfileTargetCatalog> catalogs,
  ) {
    final active = _findCatalog(catalogs, widget.activeProfileId);
    return [
      ?active,
      for (final catalog in catalogs)
        if (catalog.profileId != widget.activeProfileId) catalog,
    ];
  }

  int? _resolveSelectedId(List<ProfileTargetCatalog> ordered) {
    if (ordered.isEmpty) return null;
    if (_findCatalog(ordered, _selectedProfileId) != null) {
      return _selectedProfileId;
    }
    if (_findCatalog(ordered, widget.activeProfileId) != null) {
      return widget.activeProfileId;
    }
    return ordered.first.profileId;
  }

  _TargetItem? _matchEntry({
    required AppProxyTarget target,
    required String title,
    required String subtitle,
    required String catalogLabel,
    required bool canTest,
    required Map<int, String> activePrefixes,
    required Set<String> liveNames,
    required List<String> liveRuntimeNames,
  }) {
    final runtimeName = canTest
        ? resolveRuntimeProxyName(
            target,
            activeProfileId: widget.activeProfileId,
            activePrefixes: activePrefixes,
            liveProxyNames: liveNames,
          )
        : null;
    if (runtimeName != null) liveRuntimeNames.add(runtimeName);
    if (!_query.matches([title, subtitle, catalogLabel])) return null;
    return _TargetItem(
      target: target,
      title: title,
      subtitle: subtitle,
      runtimeName: runtimeName,
    );
  }

  _TargetSection _buildBasicSection(AppLocalizations l) {
    final items = <_TargetItem>[
      if (widget.allowFollow)
        _TargetItem(
          target: AppProxyTarget.followTarget,
          title: l.appProxyFollowPrimary,
        ),
      _TargetItem(target: AppProxyTarget.directTarget, title: l.direct),
      _TargetItem(target: AppProxyTarget.rejectTarget, title: l.appProxyReject),
    ].whereMatches(_query, (item) => [item.title]).toList();
    return _TargetSection(title: l.appProxyBasicTargets, items: items);
  }

  ({List<_TargetItem> groups, List<_TargetItem> nodes, List<String> live})
  _collectEntries(
    ProfileTargetCatalog catalog, {
    required bool isSecondary,
    required bool canTest,
    required String label,
    required Map<int, String> activePrefixes,
    required Set<String> liveNames,
  }) {
    final live = <String>[];
    final groups = <_TargetItem>[];
    final nodes = <_TargetItem>[];
    for (final entry in catalog.groups.entries) {
      final item = _matchEntry(
        target: AppProxyTarget.group(
          entry.key,
          profileId: isSecondary ? catalog.profileId : null,
        ),
        title: entry.key,
        subtitle: entry.value,
        catalogLabel: label,
        canTest: canTest,
        activePrefixes: activePrefixes,
        liveNames: liveNames,
        liveRuntimeNames: live,
      );
      if (item != null) groups.add(item);
    }
    for (final entry in catalog.nodes.entries) {
      final item = _matchEntry(
        target: AppProxyTarget.node(
          entry.key,
          profileId: isSecondary ? catalog.profileId : null,
          fingerprint: entry.value.fingerprint,
        ),
        title: entry.key,
        subtitle: entry.value.type,
        catalogLabel: label,
        canTest: canTest,
        activePrefixes: activePrefixes,
        liveNames: liveNames,
        liveRuntimeNames: live,
      );
      if (item != null) nodes.add(item);
    }
    return (groups: groups, nodes: nodes, live: live);
  }

  List<_TargetSection> _buildCatalogSections(
    AppLocalizations l,
    ProfileTargetCatalog catalog, {
    required bool multiSearch,
    required Map<int, String> activePrefixes,
    required Set<String> liveNames,
  }) {
    final isSecondary = catalog.profileId != widget.activeProfileId;
    final prefix = isSecondary ? activePrefixes[catalog.profileId] : '';
    final canTest =
        catalog.loadError == null &&
        (!isSecondary || (!widget.hasUnsavedChanges && prefix != null));
    final showSaveHint = isSecondary && catalog.loadError == null && !canTest;
    final label = _catalogLabel(catalog);
    final collected = _collectEntries(
      catalog,
      isSecondary: isSecondary,
      canTest: canTest,
      label: label,
      activePrefixes: activePrefixes,
      liveNames: liveNames,
    );
    final topItems = <_TargetItem>[
      if (isSecondary &&
          widget.allowProfile &&
          _query.matches([l.appProxyUseEntireSubscription, label]))
        _TargetItem(
          target: AppProxyTarget.profile(
            catalog.profileId,
            name: catalog.label,
          ),
          title: l.appProxyUseEntireSubscription,
          subtitle: label,
        ),
    ];
    final errorText =
        catalog.loadError != null && (_query.isEmpty || _query.matches([label]))
        ? l.appProxyCatalogLoadError(catalog.loadError!)
        : null;
    final result = <_TargetSection>[
      if (topItems.isNotEmpty || errorText != null)
        _TargetSection(
          title: multiSearch ? label : null,
          items: topItems,
          errorText: errorText,
        ),
      if (collected.groups.isNotEmpty)
        _TargetSection(
          title: multiSearch ? '$label · ${l.proxyGroup}' : l.proxyGroup,
          items: collected.groups,
          batchTestNames: canTest ? collected.live : const [],
        ),
      if (collected.nodes.isNotEmpty)
        _TargetSection(
          title: multiSearch
              ? '$label · ${l.appProxyNodeBadge}'
              : l.appProxyNodeBadge,
          items: collected.nodes,
          batchTestNames: collected.groups.isEmpty && canTest
              ? collected.live
              : const [],
        ),
    ];
    if (showSaveHint && result.isNotEmpty) {
      final last = result.removeLast();
      result.add(
        _TargetSection(
          title: last.title,
          items: last.items,
          errorText: last.errorText,
          batchTestNames: last.batchTestNames,
          footer: l.appProxySaveToTestDelayHint,
        ),
      );
    }
    return result;
  }

  Widget _buildCatalogSwitcher(
    List<ProfileTargetCatalog> ordered,
    int? selectedId,
  ) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 8,
          children: [
            for (final catalog in ordered)
              Chip(
                label: _catalogLabel(catalog),
                selected: catalog.profileId == selectedId,
                onPressed: () =>
                    setState(() => _selectedProfileId = catalog.profileId),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _buildSectionSliver(
    AppLocalizations l,
    _TargetSection section, {
    required bool isLast,
  }) {
    final entries = <_TargetItem?>[
      if (section.errorText != null) null,
      ...section.items,
    ];
    final actions = section.batchTestNames.isEmpty
        ? const <IconButtonData>[]
        : [
            IconButtonData(
              glyph: AppGlyphs.bolt,
              tooltip: l.appProxyTestSubscriptionDelays,
              onPressed: () => _handleTestBatch(section.batchTestNames),
            ),
          ];
    return generateSliverSection<_TargetItem?>(
      title: section.title,
      actions: actions,
      items: entries,
      footer: section.footer,
      last: isLast,
      itemBuilder: (item) => item == null
          ? _CatalogErrorRow(message: section.errorText!)
          : _TargetRow(
              item: item,
              isSelected: _targetsMatch(
                widget.current,
                item.target,
                widget.activeProfileId,
              ),
              onPressed: () => _handleSelect(item.target),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final catalogsAsync = ref.watch(appProxyCatalogsProvider);
    final activePrefixes = ref.watch(activeSynthesizedSubPrefixesProvider);
    final liveNames = ref.watch(liveAppProxyNamesProvider);
    final ordered = _orderedCatalogs(catalogsAsync.value ?? const []);
    final showSwitcher = ordered.length > 1 && _query.isEmpty;
    final selectedId = _resolveSelectedId(ordered);
    final visibleCatalogs = showSwitcher && selectedId != null
        ? [?(_findCatalog(ordered, selectedId))]
        : ordered;
    final basic = _buildBasicSection(l);
    final catalogSections = [
      for (final catalog in visibleCatalogs)
        ..._buildCatalogSections(
          l,
          catalog,
          multiSearch: ordered.length > 1 && _query.isNotEmpty,
          activePrefixes: activePrefixes,
          liveNames: liveNames,
        ),
    ];
    final bannerError = catalogsAsync.hasError
        ? l.appProxyCatalogLoadError(compactError(catalogsAsync.error!))
        : null;
    final isEmpty = basic.isEmpty && catalogSections.isEmpty;
    return Scaffold(
      title: l.appProxyTargetPickerTitle,
      searchState: AppBarSearchState(onSearch: _handleSearch),
      body: Builder(
        builder: (context) => NullStatusSwitcher(
          isLoading: catalogsAsync.isLoading && !catalogsAsync.hasValue,
          isEmpty: isEmpty && bannerError == null,
          isSearching: _query.isNotEmpty,
          nullStatus: NullStatus(
            label: l.appProxyNoMatchingTargets,
            illustration: NullStatusIllustration.data,
          ),
          child: CustomScrollView(
            controller: _controller,
            slivers: [
              SliverSections(
                bottom: 20,
                banner: bannerError == null
                    ? null
                    : ErrorBanner(message: bannerError),
                slivers: [
                  if (!basic.isEmpty)
                    _buildSectionSliver(
                      l,
                      basic,
                      isLast: catalogSections.isEmpty && !showSwitcher,
                    ),
                  if (showSwitcher) _buildCatalogSwitcher(ordered, selectedId),
                  for (final (index, section) in catalogSections.indexed)
                    _buildSectionSliver(
                      l,
                      section,
                      isLast: index == catalogSections.length - 1,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TargetRow extends StatelessWidget {
  const _TargetRow({
    required this.item,
    required this.isSelected,
    required this.onPressed,
  });

  final _TargetItem item;
  final bool isSelected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final runtimeName = item.runtimeName;
    final subtitle = item.subtitle;
    return DecorationListItem(
      isSelected: isSelected,
      onPressed: onPressed,
      title: TooltipText(
        text: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      subtitle: subtitle == null || subtitle.isEmpty
          ? null
          : TooltipLabel(subtitle, maxLines: 1),
      trailing: runtimeName == null && !isSelected
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                if (runtimeName != null)
                  _TargetDelayButton(runtimeName: runtimeName),
                if (isSelected) const SelectionCheck(),
              ],
            ),
    );
  }
}

class _CatalogErrorRow extends StatelessWidget {
  const _CatalogErrorRow({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DecorationListItem(
      invalid: true,
      leading: GlyphIcon(AppGlyphs.warning, color: cs.onErrorContainer),
      title: Text(
        message,
        style: AppTextStyle.subheadline
            .of(context)
            .copyWith(color: cs.onErrorContainer),
      ),
    );
  }
}

class _TargetDelayButton extends ConsumerWidget {
  const _TargetDelayButton({required this.runtimeName});

  final String runtimeName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final delay = ref.watch(delayProvider(proxyName: runtimeName));
    final phase = ref.watch(delayTestPhaseProvider(proxyName: runtimeName));
    void handleTest() => unawaited(
      ref
          .read(appProxyActionProvider.notifier)
          .testTargetDelay(runtimeName)
          .catchError((Object _) {}),
    );
    final Widget content = switch (phase) {
      DelayTestPhase.running => const ActivityIndicator(size: 16),
      DelayTestPhase.queued => GlyphIcon(
        AppGlyphs.clock,
        size: 16,
        color: context.colorScheme.onSurfaceVariant.opacity38,
      ),
      null when delay == null => const GlyphIcon(AppGlyphs.bolt, size: 16),
      null => Text(
        delay! > 0 ? '$delay ms' : delayFailureText(delay, l),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyle.caption2
            .of(context, emphasized: true)
            .copyWith(color: context.colorScheme.delayColor(delay)),
      ),
    };
    return Semantics(
      button: true,
      label: l.delayTest,
      child: HoverTooltip(
        message: l.delayTest,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: handleTest,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            child: Center(widthFactor: 1, child: content),
          ),
        ),
      ),
    );
  }
}
