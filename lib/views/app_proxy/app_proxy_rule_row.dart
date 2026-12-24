import 'package:fl_clash/common/app_proxy/app_proxy_path.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/app_proxy.dart';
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
        if (!isAndroid && !tunOn && !sysProxy)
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

class AppProxyRuleRow extends StatelessWidget {
  const AppProxyRuleRow({
    super.key,
    required this.rule,
    required this.mode,
    required this.isAndroid,
    required this.activeProfileId,
    required this.catalogs,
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
  final ValueChanged<bool> onToggle;
  final ValueChanged<AppProxyTarget> onQuickTarget;
  final VoidCallback onPickTarget;
  final VoidCallback? onTestDelay;
  final VoidCallback onDelete;
  final VoidCallback onTap;

  String _subtitleText(AppLocalizations l, String title, bool missing) {
    if (missing) return l.appProxyMissingBadge;
    if (rule.matchMode == AppProxyMatchMode.directoryImage &&
        (rule.matchDirectory?.isNotEmpty ?? false)) {
      return rule.matchDirectory!;
    }
    return rule.appKey != title
        ? rule.appKey
        : appProxyMatchModeLabel(l, rule.matchMode);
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
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final colors = context.colorScheme;
    final title = rule.label.isNotEmpty
        ? rule.label
        : (rule.matchMode == AppProxyMatchMode.exactPath
              ? imageNameOf(rule.appKey)
              : rule.appKey);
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
    final glyph = switch (rule.matchMode) {
      AppProxyMatchMode.exactPath => AppGlyphs.computer,
      AppProxyMatchMode.directoryImage => AppGlyphs.layers,
      AppProxyMatchMode.processName => AppGlyphs.settings,
      AppProxyMatchMode.packageName => AppGlyphs.appsList,
    };
    final contentOpacity = rule.enabled ? 1.0 : 0.55;
    final subtitleText = _subtitleText(l, title, missing);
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
          child: Text(
            subtitleText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: missing
                ? context.listSubtitleStyle.copyWith(color: colors.error)
                : context.listSubtitleStyle,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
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
