import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/app_proxy.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import 'app_proxy_target_picker.dart';
import 'app_proxy_widgets.dart';

Future<void> showAppProxySettingsSheet({
  required BuildContext context,
  required AppProxyMode initialMode,
  required int? activeProfileId,
  required int? initialScopeId,
  required AppProxyDefaultOutbound globalDefaultOutbound,
  required AppProxyDefaultOutbound? profileDefaultOutbound,
  required List<ProfileTargetCatalog> catalogs,
  required bool hasUnsavedChanges,
  required ValueChanged<AppProxyMode> onModeChanged,
  required ValueChanged<int?> onScopeChanged,
  required void Function(int? scopeId, AppProxyDefaultOutbound next)
  onDefaultOutboundChanged,
}) => showFormSheet<void>(
  context: context,
  builder: (_) => _AppProxySettingsSheet(
    initialMode: initialMode,
    activeProfileId: activeProfileId,
    initialScopeId: initialScopeId,
    globalDefaultOutbound: globalDefaultOutbound,
    profileDefaultOutbound: profileDefaultOutbound,
    catalogs: catalogs,
    hasUnsavedChanges: hasUnsavedChanges,
    onModeChanged: onModeChanged,
    onScopeChanged: onScopeChanged,
    onDefaultOutboundChanged: onDefaultOutboundChanged,
  ),
);

class _AppProxySettingsSheet extends StatefulWidget {
  const _AppProxySettingsSheet({
    required this.initialMode,
    required this.activeProfileId,
    required this.initialScopeId,
    required this.globalDefaultOutbound,
    required this.profileDefaultOutbound,
    required this.catalogs,
    required this.hasUnsavedChanges,
    required this.onModeChanged,
    required this.onScopeChanged,
    required this.onDefaultOutboundChanged,
  });

  final AppProxyMode initialMode;
  final int? activeProfileId;
  final int? initialScopeId;
  final AppProxyDefaultOutbound globalDefaultOutbound;
  final AppProxyDefaultOutbound? profileDefaultOutbound;
  final List<ProfileTargetCatalog> catalogs;
  final bool hasUnsavedChanges;
  final ValueChanged<AppProxyMode> onModeChanged;
  final ValueChanged<int?> onScopeChanged;
  final void Function(int? scopeId, AppProxyDefaultOutbound next)
  onDefaultOutboundChanged;

  @override
  State<_AppProxySettingsSheet> createState() => _AppProxySettingsSheetState();
}

class _AppProxySettingsSheetState extends State<_AppProxySettingsSheet> {
  late AppProxyMode _mode = widget.initialMode;
  late int? _scopeId = widget.initialScopeId;
  late AppProxyDefaultOutbound _globalDefault = widget.globalDefaultOutbound;
  late AppProxyDefaultOutbound _profileDefault =
      widget.profileDefaultOutbound ?? const AppProxyDefaultOutbound();

  AppProxyDefaultOutbound get _current =>
      _scopeId == null ? _globalDefault : _profileDefault;

  void _updateCurrent(AppProxyDefaultOutbound next) {
    setState(() {
      if (_scopeId == null) {
        _globalDefault = next;
      } else {
        _profileDefault = next;
      }
    });
    widget.onDefaultOutboundChanged(_scopeId, next);
  }

  String _modeDesc(AppLocalizations l) => switch (_mode) {
    AppProxyMode.off => l.appProxyOffDesc,
    AppProxyMode.rules => l.appProxyRulesDesc,
    AppProxyMode.whitelist => l.appProxyWhitelistDesc,
    AppProxyMode.blacklist => l.appProxyBlacklistDesc,
  };

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final current = _current;
    final secondaryItems = <Widget>[
      if (_mode != AppProxyMode.off) ...[
        if (widget.activeProfileId case final profileId?)
          ListItem<int?>.options(
            title: Text(l.appProxyScope),
            options: [null, profileId],
            value: _scopeId,
            textBuilder: (id) => id == null
                ? l.appProxyGlobalScope
                : l.appProxySubscriptionScope,
            onChanged: (id) {
              setState(() => _scopeId = id);
              widget.onScopeChanged(id);
            },
          ),
        if (_mode == AppProxyMode.rules) ...[
          DecorationListItem(
            title: Text(l.appProxyDefaultOutbound),
            trailing: appProxyChevronValue(
              context,
              appProxyTargetDisplayLabel(
                context,
                current.target,
                activeProfileId: widget.activeProfileId,
                catalogs: widget.catalogs,
              ),
              color:
                  isAppProxyTargetMissing(
                    current.target,
                    activeProfileId: widget.activeProfileId,
                    catalogs: widget.catalogs,
                  )
                  ? context.colorScheme.error
                  : null,
            ),
            onPressed: () async {
              final picked = await showAppProxyTargetPicker(
                context: context,
                current: current.target,
                activeProfileId: widget.activeProfileId,
                hasUnsavedChanges: widget.hasUnsavedChanges,
              );
              if (picked == null || !mounted) return;
              _updateCurrent(current.copyWith(target: picked));
            },
          ),
          if (isAppProxyProfileTarget(current.target))
            ...appProxyRouteOptionRows(
              l,
              routeMode: current.routeMode,
              rejectMissing: current.rejectMissing,
              onRouteModeChanged: (v) =>
                  _updateCurrent(current.copyWith(routeMode: v)),
              onRejectMissingChanged: (v) =>
                  _updateCurrent(current.copyWith(rejectMissing: v)),
            ),
        ],
      ],
    ];
    return Scaffold(
      title: l.settings,
      body: SectionsView(
        shrinkWrap: true,
        bottom: 20,
        children: [
          generateSection(
            items: [
              ListItem<AppProxyMode>.options(
                title: Text(l.mode),
                options: AppProxyMode.values,
                value: _mode,
                textBuilder: (mode) => appProxyModeLabel(l, mode),
                onChanged: (mode) {
                  if (mode == _mode) return;
                  setState(() => _mode = mode);
                  widget.onModeChanged(mode);
                },
              ),
            ],
            footer: _modeDesc(l),
            last: secondaryItems.isEmpty,
          ),
          if (secondaryItems.isNotEmpty)
            generateSection(
              items: secondaryItems,
              footer: _scopeId != null ? l.appProxyGlobalTakesPrecedence : null,
              last: true,
            ),
        ],
      ),
    );
  }
}
