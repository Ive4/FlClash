import 'package:fl_clash/common/app_proxy/app_proxy_path.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_proxy_target_picker.dart';
import 'app_proxy_widgets.dart';

class AppProxyDiagnostics extends ConsumerWidget {
  const AppProxyDiagnostics({
    super.key,
    required this.isAndroid,
    required this.saveError,
    required this.saving,
    required this.onRetrySave,
    required this.catalogError,
    required this.missingCount,
    required this.onFilterMissing,
  });

  final bool isAndroid;
  final String? saveError;
  final bool saving;
  final VoidCallback onRetrySave;
  final String? catalogError;
  final int missingCount;
  final VoidCallback onFilterMissing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final isStart = ref.watch(isStartProvider);
    final clashMode = ref.watch(patchClashConfigProvider.select((s) => s.mode));
    final tunOn = ref.watch(
      patchClashConfigProvider.select((s) => s.tun.enable),
    );
    final sysProxy = ref.watch(
      networkSettingProvider.select((s) => s.systemProxy),
    );
    final androidAccess = ref.watch(
      vpnSettingProvider.select((s) => s.accessControlProps.enable),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (saveError case final error?)
          appProxyInlineNotice(
            context,
            glyph: AppGlyphs.error,
            message: error,
            error: true,
            trailing: TonalButton(
              size: TonalButtonSize.compact,
              label: l.retry,
              onPressed: saving ? null : onRetrySave,
            ),
          ),
        if (catalogError case final error?)
          appProxyInlineNotice(
            context,
            glyph: AppGlyphs.warning,
            message: l.appProxyCatalogLoadError(error),
            warning: true,
          ),
        if (clashMode != Mode.rule)
          appProxyInlineNotice(
            context,
            glyph: AppGlyphs.warning,
            message: l.appProxyRuleModeHint,
            warning: true,
            trailing: TonalButton(
              size: TonalButtonSize.compact,
              label: l.appProxySwitchToRuleMode,
              onPressed: () =>
                  ref.read(setupActionProvider.notifier).changeMode(Mode.rule),
            ),
          ),
        if (missingCount > 0)
          appProxyInlineNotice(
            context,
            glyph: AppGlyphs.warning,
            message: l.appProxyMissingTargets(missingCount),
            warning: true,
            onPressed: onFilterMissing,
          ),
        if (!isAndroid && isStart && !tunOn && !sysProxy)
          appProxyInlineNotice(
            context,
            glyph: AppGlyphs.info,
            message: l.appProxyIngressHint,
          ),
        if (isAndroid && androidAccess)
          appProxyInlineNotice(
            context,
            glyph: AppGlyphs.info,
            message: l.appProxyAndroidAccessHint,
          ),
      ],
    );
  }
}

class AppProxyRuleRow extends ConsumerWidget {
  const AppProxyRuleRow({
    super.key,
    required this.rule,
    required this.mode,
    required this.isAndroid,
    required this.activeProfileId,
    required this.catalogs,
    this.runtimeName,
    required this.onToggle,
    required this.onQuickTarget,
    required this.onPickTarget,
    required this.onTestDelay,
    required this.onDelete,
    required this.onTap,
  });

  final AppProxyRule rule;
  final AppProxyMode mode;
  final bool isAndroid;
  final int? activeProfileId;
  final List<ProfileTargetCatalog> catalogs;
  final String? runtimeName;
  final ValueChanged<bool> onToggle;
  final ValueChanged<AppProxyTarget> onQuickTarget;
  final VoidCallback onPickTarget;
  final VoidCallback? onTestDelay;
  final VoidCallback onDelete;
  final VoidCallback onTap;

  String _primaryDetail(String title) {
    if (rule.matchMode == AppProxyMatchMode.directoryImage &&
        (rule.matchDirectory?.isNotEmpty ?? false)) {
      final exe = imageNameOf(rule.appKey);
      if (exe.isNotEmpty && exe.toLowerCase() != title.toLowerCase()) {
        return '$exe · ${rule.matchDirectory}';
      }
      return rule.matchDirectory!;
    }
    if (rule.matchMode == AppProxyMatchMode.exactPath ||
        rule.matchMode == AppProxyMatchMode.packageName) {
      return rule.appKey;
    }
    final name = imageNameOf(rule.appKey);
    return name.isNotEmpty && name.toLowerCase() != title.toLowerCase()
        ? name
        : '';
  }

  Widget _metaChip(
    BuildContext context,
    String label, {
    Color? bg,
    Color? fg,
    double? maxWidth,
  }) {
    final colors = context.colorScheme;
    final chip = TonalChip(
      label: label,
      color: bg ?? context.raisedSurfaceLevel.colorOf(colors),
      foregroundColor: fg ?? colors.onSurfaceVariant,
    );
    if (maxWidth == null) return chip;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: chip,
    );
  }

  Widget _buildMetadataTags(
    BuildContext context, {
    required AppLocalizations l,
    required bool isBlacklist,
    required bool isMobile,
    required bool missing,
    required String groupNow,
  }) {
    final colors = context.colorScheme;
    final enabledCustom = rule.customRules.where((c) => c.enabled).length;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!isBlacklist && missing)
          _metaChip(
            context,
            l.appProxyMissingBadge,
            bg: colors.error.opacity15,
            fg: colors.error,
          ),
        _metaChip(context, appProxyMatchModeLabel(l, rule.matchMode)),
        if (!isBlacklist && groupNow.isNotEmpty)
          _metaChip(
            context,
            '→ $groupNow',
            bg: colors.primary.opacity10,
            fg: colors.primary,
            maxWidth: 160,
          ),
        if (!isBlacklist && isAppProxyProfileTarget(rule.target))
          rule.routeMode == AppProxyRouteMode.forceOutbound
              ? _metaChip(
                  context,
                  l.appProxyForceOutbound,
                  bg: colors.primary.opacity15,
                  fg: colors.primary,
                )
              : _metaChip(context, l.appProxyFollowRules),
        if (!isBlacklist && enabledCustom > 0)
          _metaChip(
            context,
            l.appProxyCustomRuleCount(enabledCustom),
            bg: colors.tertiary.opacity15,
            fg: colors.tertiary,
          ),
        if (isBlacklist) _metaChip(context, l.direct),
        if (!rule.udp)
          _metaChip(
            context,
            l.appProxyUdpDisabled,
            bg: colors.warningContainer,
            fg: colors.onWarningContainer,
          ),
        if (!isBlacklist && isMobile && runtimeName != null)
          AppProxyDelayBadge(proxyName: runtimeName!),
      ],
    );
  }

  List<PopupMenuItem> _menuItems(AppLocalizations l, bool isBlacklist) => [
    if (!isBlacklist) ...[
      PopupMenuItem(
        glyph: AppGlyphs.target,
        label: l.appProxyTargetPickerTitle,
        onPressed: onPickTarget,
      ),
      PopupMenuItem(
        label: l.appProxyFollowPrimary,
        checked: rule.target == AppProxyTarget.followTarget,
        section: PopupMenuSection(title: l.target),
        onPressed: () => onQuickTarget(AppProxyTarget.followTarget),
      ),
      PopupMenuItem(
        label: l.direct,
        checked: rule.target == AppProxyTarget.directTarget,
        onPressed: () => onQuickTarget(AppProxyTarget.directTarget),
      ),
      PopupMenuItem(
        label: l.appProxyReject,
        checked: rule.target == AppProxyTarget.rejectTarget,
        onPressed: () => onQuickTarget(AppProxyTarget.rejectTarget),
      ),
    ],
    if (onTestDelay != null)
      PopupMenuItem(
        glyph: AppGlyphs.bolt,
        label: l.delayTest,
        section: const PopupMenuSection(),
        onPressed: onTestDelay,
      ),
    PopupMenuItem(
      glyph: AppGlyphs.edit,
      label: l.edit,
      section: onTestDelay == null ? const PopupMenuSection() : null,
      onPressed: onTap,
    ),
    PopupMenuItem(
      danger: true,
      glyph: AppGlyphs.delete,
      label: l.delete,
      section: const PopupMenuSection(),
      onPressed: onDelete,
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final isMobile = ref.watch(isMobileViewProvider);
    final fallbackTitle = rule.matchMode == AppProxyMatchMode.packageName
        ? rule.appKey
        : imageNameOf(rule.appKey);
    final title = rule.label.isNotEmpty
        ? rule.label
        : (fallbackTitle.isNotEmpty ? fallbackTitle : rule.appKey);
    final isBlacklist = mode == AppProxyMode.blacklist;
    final missing =
        !isBlacklist &&
        isAppProxyTargetMissing(
          rule.target,
          activeProfileId: activeProfileId,
          catalogs: catalogs,
        );
    final crossSub =
        !isBlacklist && rule.target.isCrossSubscription(activeProfileId);
    final targetLabel = appProxyTargetDisplayLabel(
      context,
      rule.target,
      activeProfileId: activeProfileId,
      catalogs: catalogs,
    );
    final groupNow =
        !isBlacklist &&
            runtimeName != null &&
            rule.target.kind == AppProxyTargetKind.group
        ? ref.watch(
            groupsProvider.select(
              (groups) => groups.getGroup(runtimeName!)?.realNow ?? '',
            ),
          )
        : '';
    final glyph = switch (rule.matchMode) {
      AppProxyMatchMode.exactPath => AppGlyphs.computer,
      AppProxyMatchMode.directoryImage => AppGlyphs.layers,
      AppProxyMatchMode.processName => AppGlyphs.settings,
      AppProxyMatchMode.packageName => AppGlyphs.appsList,
    };
    final contentOpacity = rule.enabled ? 1.0 : 0.55;
    final detail = _primaryDetail(title);
    final tags = _buildMetadataTags(
      context,
      l: l,
      isBlacklist: isBlacklist,
      isMobile: isMobile,
      missing: missing,
      groupNow: groupNow,
    );
    return ContextMenuRegion(
      menuItems: _menuItems(l, isBlacklist),
      child: DecorationListItem(
        contentPadding: EdgeInsetsDirectional.only(
          start: context.listInsets.leading,
          end: context.listInsets.trailing - Switch.edgeInset,
        ),
        leading: Opacity(
          opacity: contentOpacity,
          child: isAndroid
              ? PackageIcon(packageName: rule.appKey, size: 38)
              : GlyphIcon(glyph),
        ),
        title: Opacity(
          opacity: contentOpacity,
          child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        subtitle: Opacity(
          opacity: contentOpacity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              if (detail.isNotEmpty)
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.listSubtitleStyle,
                ),
              tags,
            ],
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            if (!isBlacklist && !isMobile && runtimeName != null)
              Opacity(
                opacity: contentOpacity,
                child: AppProxyDelayBadge(proxyName: runtimeName!),
              ),
            if (!isBlacklist)
              Opacity(
                opacity: contentOpacity,
                child: appProxyTargetPill(
                  context,
                  label: targetLabel,
                  target: rule.target,
                  missing: missing,
                  crossSub: crossSub,
                  onPressed: onPickTarget,
                ),
              ),
            Switch(value: rule.enabled, onChanged: onToggle),
          ],
        ),
        onPressed: onTap,
      ),
    );
  }
}
