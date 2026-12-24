import 'package:fl_clash/common/app_proxy/app_proxy_path.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/app_proxy.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_proxy_target_picker.dart';
import 'app_proxy_widgets.dart';

class AppProxyRuleSheetResult {
  const AppProxyRuleSheetResult.saved(AppProxyRule this.rule) : deleted = false;
  const AppProxyRuleSheetResult.deleted() : rule = null, deleted = true;

  final AppProxyRule? rule;
  final bool deleted;
}

Future<AppProxyRuleSheetResult?> showAppProxyRuleSheet({
  required BuildContext context,
  required AppProxyRule rule,
  required int? activeProfileId,
  required bool isAndroid,
  required List<ProfileTargetCatalog> catalogs,
  AppProxyMode mode = AppProxyMode.rules,
  bool hasUnsavedChanges = false,
}) => showFormSheet<AppProxyRuleSheetResult>(
  context: context,
  builder: (_) => _AppProxyRuleSheet(
    rule: rule,
    activeProfileId: activeProfileId,
    isAndroid: isAndroid,
    catalogs: catalogs,
    mode: mode,
    hasUnsavedChanges: hasUnsavedChanges,
  ),
);

class _AppProxyRuleSheet extends ConsumerStatefulWidget {
  const _AppProxyRuleSheet({
    required this.rule,
    required this.activeProfileId,
    required this.isAndroid,
    required this.catalogs,
    required this.mode,
    required this.hasUnsavedChanges,
  });

  final AppProxyRule rule;
  final int? activeProfileId;
  final bool isAndroid;
  final List<ProfileTargetCatalog> catalogs;
  final AppProxyMode mode;
  final bool hasUnsavedChanges;

  @override
  ConsumerState<_AppProxyRuleSheet> createState() => _AppProxyRuleSheetState();
}

class _AppProxyRuleSheetState extends ConsumerState<_AppProxyRuleSheet> {
  static const _desktopModes = [
    AppProxyMatchMode.exactPath,
    AppProxyMatchMode.directoryImage,
    AppProxyMatchMode.processName,
  ];

  late final TextEditingController _labelCtrl;
  late final TextEditingController _appKeyCtrl;
  late final TextEditingController _matchDirCtrl;
  late AppProxyMatchMode _matchMode;
  late AppProxyTarget _target;
  late AppProxyRouteMode _routeMode;
  late bool _rejectMissing;
  late bool _udp;
  late List<AppProxyCustomRule> _customRules;
  AppProxyRuleValidationIssue? _issue;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _labelCtrl = TextEditingController(text: rule.label);
    _appKeyCtrl = TextEditingController(text: rule.appKey);
    _matchDirCtrl = TextEditingController(text: rule.matchDirectory ?? '');
    _matchMode = widget.isAndroid
        ? AppProxyMatchMode.packageName
        : (rule.matchMode == AppProxyMatchMode.packageName
              ? AppProxyMatchMode.processName
              : rule.matchMode);
    _target = rule.target;
    _routeMode = rule.routeMode;
    _rejectMissing = rule.rejectMissing;
    _udp = rule.udp;
    _customRules = List<AppProxyCustomRule>.of(rule.customRules);
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _appKeyCtrl.dispose();
    _matchDirCtrl.dispose();
    super.dispose();
  }

  String _suggestedDir(String key) =>
      detectSuggestedMatchDir(key) ?? parentDirectoryOf(key) ?? '';

  void _handleSave() {
    final draft = widget.rule.copyWith(
      label: _labelCtrl.text.trim(),
      appKey: _appKeyCtrl.text.trim(),
      matchMode: _matchMode,
      matchDirectory: _matchMode == AppProxyMatchMode.directoryImage
          ? _matchDirCtrl.text.trim()
          : null,
      target: _target,
      routeMode: _routeMode,
      rejectMissing: _rejectMissing,
      udp: _udp,
      customRules: _customRules,
    );
    final issue = validateAppProxyRule(draft, isAndroid: widget.isAndroid);
    if (issue != null) {
      setState(() => _issue = issue);
      return;
    }
    Navigator.of(context).pop(AppProxyRuleSheetResult.saved(draft));
  }

  void _setMatchDir(String? dir) {
    if (dir != null) setState(() => _matchDirCtrl.text = dir);
    setState(() => _issue = null);
  }

  Future<void> _pickTarget() async {
    final picked = await showAppProxyTargetPicker(
      context: context,
      current: _target,
      activeProfileId: widget.activeProfileId,
      hasUnsavedChanges: widget.hasUnsavedChanges,
    );
    if (picked != null && mounted) setState(() => _target = picked);
  }

  Future<void> _editCustomRule({int? index}) async {
    final initial = index == null
        ? const AppProxyCustomRule(
            kind: AppProxyCustomRuleKind.domainSuffix,
            value: '',
          )
        : _customRules[index];
    final res = await showFormSheet<({AppProxyCustomRule? rule, bool deleted})>(
      context: context,
      builder: (_) => _CustomRuleEditorSheet(
        rule: initial,
        isNew: index == null,
        activeProfileId: widget.activeProfileId,
        catalogs: widget.catalogs,
        hasUnsavedChanges: widget.hasUnsavedChanges,
      ),
    );
    if (res == null || !mounted) return;
    setState(() {
      if (res.deleted) {
        if (index != null) _customRules.removeAt(index);
      } else if (res.rule case final updated?) {
        if (index == null) {
          _customRules.add(updated);
        } else {
          _customRules[index] = updated;
        }
      }
      _issue = null;
    });
  }

  String? _directoryHint(AppLocalizations l) {
    if (widget.isAndroid || _matchMode == AppProxyMatchMode.processName) {
      return null;
    }
    final key = _appKeyCtrl.text.trim();
    if (isWindowsAppsPath(key) ||
        isWindowsAppsPath(_matchDirCtrl.text.trim())) {
      return l.appProxyWindowsAppsHint;
    }
    return detectSuggestedMatchDir(key) != null
        ? l.appProxyVersionedDirHint
        : null;
  }

  Widget _buildRoutingSection(AppLocalizations l) {
    final label = appProxyTargetDisplayLabel(
      context,
      _target,
      activeProfileId: widget.activeProfileId,
      catalogs: widget.catalogs,
    );
    final missing = isAppProxyTargetMissing(
      _target,
      activeProfileId: widget.activeProfileId,
      catalogs: widget.catalogs,
    );
    final crossSub = _target.isCrossSubscription(widget.activeProfileId);
    final runtimeName = resolveRuntimeProxyName(
      _target,
      activeProfileId: widget.activeProfileId,
      activePrefixes: ref.watch(activeSynthesizedSubPrefixesProvider),
      liveProxyNames: ref.watch(liveAppProxyNamesProvider),
    );
    final saveHint =
        runtimeName == null &&
        widget.hasUnsavedChanges &&
        (_target.kind == AppProxyTargetKind.group ||
            _target.kind == AppProxyTargetKind.node);
    return generateSection(
      title: l.target,
      footer: saveHint ? l.appProxySaveToTestDelayHint : null,
      items: [
        DecorationListItem(
          title: Text(l.target),
          subtitle: crossSub || missing
              ? Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (crossSub)
                      appProxyTargetPill(
                        context,
                        label: l.appProxyCrossSubBadge,
                        target: _target,
                        crossSub: true,
                      ),
                    if (missing)
                      appProxyTargetPill(
                        context,
                        label: l.appProxyMissingBadge,
                        target: _target,
                        missing: true,
                      ),
                  ],
                )
              : null,
          trailing: appProxyChevronValue(
            context,
            label,
            color: missing ? context.colorScheme.error : null,
            leading: runtimeName == null
                ? null
                : AppProxyDelayBadge(proxyName: runtimeName),
          ),
          onPressed: _pickTarget,
        ),
        if (isAppProxyProfileTarget(_target))
          ...appProxyRouteOptionRows(
            l,
            routeMode: _routeMode,
            rejectMissing: _rejectMissing,
            onRouteModeChanged: (v) => setState(() => _routeMode = v),
            onRejectMissingChanged: (v) => setState(() => _rejectMissing = v),
          ),
        ListItem.toggle(
          title: Text(l.appProxyAllowUdp),
          value: _udp,
          onChanged: (value) => setState(() => _udp = value),
        ),
      ],
    );
  }

  Widget _buildCustomRulesSection(AppLocalizations l) => generateSection(
    title: l.appProxyCustomRules,
    actions: [
      IconButtonData(
        glyph: AppGlyphs.add,
        tooltip: l.appProxyAddCustomRule,
        onPressed: _editCustomRule,
      ),
    ],
    items: [
      for (final (index, rule) in _customRules.indexed)
        ContextMenuRegion(
          menuItems: [
            PopupMenuItem(
              glyph: AppGlyphs.edit,
              label: l.edit,
              onPressed: () => _editCustomRule(index: index),
            ),
            PopupMenuItem(
              danger: true,
              glyph: AppGlyphs.delete,
              label: l.delete,
              section: const PopupMenuSection(),
              onPressed: () => setState(() {
                _customRules.removeAt(index);
                _issue = null;
              }),
            ),
          ],
          child: DecorationListItem(
            title: Text(
              rule.value.isEmpty ? l.appProxyRuleContentHint : rule.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              appProxyCustomRuleKindLabel(l, rule.kind),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.listSubtitleStyle,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                appProxyTargetPill(
                  context,
                  label: appProxyTargetDisplayLabel(
                    context,
                    rule.target,
                    activeProfileId: widget.activeProfileId,
                    catalogs: widget.catalogs,
                  ),
                  target: rule.target,
                  missing: isAppProxyTargetMissing(
                    rule.target,
                    activeProfileId: widget.activeProfileId,
                    catalogs: widget.catalogs,
                  ),
                  crossSub: rule.target.isCrossSubscription(
                    widget.activeProfileId,
                  ),
                  maxWidth: 110,
                ),
                Switch(
                  value: rule.enabled,
                  onChanged: (v) => setState(
                    () => _customRules[index] = rule.copyWith(enabled: v),
                  ),
                ),
              ],
            ),
            onPressed: () => _editCustomRule(index: index),
          ),
        ),
      if (_customRules.isEmpty)
        DecorationListItem(
          leading: const GlyphIcon(AppGlyphs.add),
          title: Text(l.appProxyAddCustomRule),
          onPressed: _editCustomRule,
        ),
    ],
  );

  Widget _buildMatchingSection(
    AppLocalizations l, {
    required bool isBlacklist,
  }) {
    final showDir =
        !widget.isAndroid && _matchMode == AppProxyMatchMode.directoryImage;
    return generateSection(
      title: l.appProxyMatchingSection,
      footer: _directoryHint(l),
      last: true,
      items: [
        FormRow(
          title: l.appProxyDisplayLabel,
          trailing: FormRowTextField(
            controller: _labelCtrl,
            hintText: l.name,
            textInputAction: TextInputAction.next,
          ),
        ),
        FormRow(
          title: l.appProxyAppKeyLabel,
          invalid: _issue == AppProxyRuleValidationIssue.emptyAppKey,
          trailing: FormRowTextField(
            controller: _appKeyCtrl,
            hintText: widget.isAndroid ? 'com.example.app' : 'app.exe',
            autocorrect: false,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() => _issue = null),
          ),
        ),
        if (!widget.isAndroid)
          ListItem<AppProxyMatchMode>.options(
            title: Text(l.appProxyMatchMode),
            options: _desktopModes,
            value: _matchMode,
            textBuilder: (mode) => appProxyMatchModeLabel(l, mode),
            onChanged: (mode) => setState(() {
              _matchMode = mode;
              if (mode == AppProxyMatchMode.directoryImage &&
                  _matchDirCtrl.text.trim().isEmpty) {
                _matchDirCtrl.text = _suggestedDir(_appKeyCtrl.text.trim());
              }
              _issue = null;
            }),
          ),
        if (showDir) ...[
          FormRow(
            title: l.appProxyMatchDirectory,
            invalid: _issue == AppProxyRuleValidationIssue.invalidDirectory,
            trailing: FormRowTextField(
              controller: _matchDirCtrl,
              hintText: r'C:\Program Files\App',
              autocorrect: false,
              onChanged: (_) => setState(() => _issue = null),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.listInsets.leading,
              vertical: 8,
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TonalButton(
                  size: TonalButtonSize.compact,
                  label: l.appProxyParentDirectory,
                  glyph: AppGlyphs.arrowUp,
                  onPressed: () {
                    final cur = _matchDirCtrl.text.trim();
                    _setMatchDir(
                      parentDirectoryOf(
                        cur.isNotEmpty ? cur : _appKeyCtrl.text,
                      ),
                    );
                  },
                ),
                TonalButton(
                  size: TonalButtonSize.compact,
                  label: l.appProxyResetDirectory,
                  glyph: AppGlyphs.reset,
                  onPressed: () =>
                      _setMatchDir(_suggestedDir(_appKeyCtrl.text.trim())),
                ),
              ],
            ),
          ),
        ],
        if (isBlacklist)
          ListItem.toggle(
            title: Text(l.appProxyAllowUdp),
            value: _udp,
            onChanged: (value) => setState(() => _udp = value),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final isBlacklist = widget.mode == AppProxyMode.blacklist;
    final error = switch (_issue) {
      AppProxyRuleValidationIssue.emptyAppKey => l.appProxyValidationEmptyKey,
      AppProxyRuleValidationIssue.invalidDirectory =>
        l.appProxyValidationInvalidDir,
      AppProxyRuleValidationIssue.invalidCustomRule =>
        l.appProxyValidationInvalidCustomRule,
      null => null,
    };
    return FormPage(
      title: l.appProxyEditRule,
      onSave: _handleSave,
      error: error,
      actions: [
        IconButtonData(
          glyph: AppGlyphs.delete,
          tooltip: l.delete,
          onPressed: () => Navigator.of(
            context,
          ).pop(const AppProxyRuleSheetResult.deleted()),
        ),
      ],
      children: [
        if (!isBlacklist) ...[
          _buildRoutingSection(l),
          _buildCustomRulesSection(l),
        ],
        _buildMatchingSection(l, isBlacklist: isBlacklist),
      ],
    );
  }
}

class _CustomRuleEditorSheet extends StatefulWidget {
  const _CustomRuleEditorSheet({
    required this.rule,
    required this.isNew,
    required this.activeProfileId,
    required this.catalogs,
    required this.hasUnsavedChanges,
  });

  final AppProxyCustomRule rule;
  final bool isNew;
  final int? activeProfileId;
  final List<ProfileTargetCatalog> catalogs;
  final bool hasUnsavedChanges;

  @override
  State<_CustomRuleEditorSheet> createState() => _CustomRuleEditorSheetState();
}

class _CustomRuleEditorSheetState extends State<_CustomRuleEditorSheet> {
  late final TextEditingController _valueCtrl;
  late AppProxyCustomRuleKind _kind;
  late AppProxyTarget _target;
  late bool _enabled;
  String? _error;

  @override
  void initState() {
    super.initState();
    _valueCtrl = TextEditingController(text: widget.rule.value);
    _kind = widget.rule.kind;
    _target = widget.rule.target;
    _enabled = widget.rule.enabled;
  }

  @override
  void dispose() {
    _valueCtrl.dispose();
    super.dispose();
  }

  void _handleSave() {
    final trimmed = _valueCtrl.text.trim();
    if (_enabled && trimmed.isEmpty) {
      setState(
        () => _error =
            context.appLocalizations.appProxyValidationInvalidCustomRule,
      );
      return;
    }
    Navigator.of(context).pop((
      rule: widget.rule.copyWith(
        kind: _kind,
        value: trimmed,
        target: _target,
        enabled: _enabled,
      ),
      deleted: false,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final targetLabel = appProxyTargetDisplayLabel(
      context,
      _target,
      activeProfileId: widget.activeProfileId,
      catalogs: widget.catalogs,
    );
    return FormPage(
      title: widget.isNew ? l.appProxyAddCustomRule : l.appProxyCustomRules,
      onSave: _handleSave,
      error: _error,
      actions: [
        if (!widget.isNew)
          IconButtonData(
            glyph: AppGlyphs.delete,
            tooltip: l.delete,
            onPressed: () =>
                Navigator.of(context).pop((rule: null, deleted: true)),
          ),
      ],
      children: [
        generateSection(
          last: true,
          items: [
            ListItem<AppProxyCustomRuleKind>.options(
              title: Text(l.mode),
              options: AppProxyCustomRuleKind.values,
              value: _kind,
              textBuilder: (kind) => appProxyCustomRuleKindLabel(l, kind),
              onChanged: (kind) => setState(() => _kind = kind),
            ),
            FormRow(
              title: l.value,
              invalid: _error != null,
              trailing: FormRowTextField(
                controller: _valueCtrl,
                hintText: l.appProxyRuleContentHint,
                autocorrect: false,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onFieldSubmitted: (_) => _handleSave(),
              ),
            ),
            DecorationListItem(
              title: Text(l.target),
              trailing: appProxyChevronValue(context, targetLabel),
              onPressed: () async {
                final picked = await showAppProxyTargetPicker(
                  context: context,
                  current: _target,
                  activeProfileId: widget.activeProfileId,
                  hasUnsavedChanges: widget.hasUnsavedChanges,
                );
                if (picked != null && mounted) setState(() => _target = picked);
              },
            ),
            ListItem.toggle(
              title: Text(l.enabled),
              value: _enabled,
              onChanged: (value) => setState(() => _enabled = value),
            ),
          ],
        ),
      ],
    );
  }
}
