import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/app_proxy.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String appProxyModeLabel(AppLocalizations l, AppProxyMode mode) =>
    switch (mode) {
      AppProxyMode.off => l.appProxyOff,
      AppProxyMode.rules => l.rules,
      AppProxyMode.whitelist => l.appProxyWhitelist,
      AppProxyMode.blacklist => l.appProxyBlacklist,
    };

String appProxyMatchModeLabel(AppLocalizations l, AppProxyMatchMode mode) =>
    switch (mode) {
      AppProxyMatchMode.exactPath => l.appProxyExactPath,
      AppProxyMatchMode.directoryImage => l.appProxyDirectoryImage,
      AppProxyMatchMode.processName => l.appProxyProcessName,
      AppProxyMatchMode.packageName => l.appProxyPackageName,
    };

String appProxyRouteModeLabel(AppLocalizations l, AppProxyRouteMode mode) =>
    mode == AppProxyRouteMode.followRules
    ? l.appProxyFollowRules
    : l.appProxyForceOutbound;

String appProxyCustomRuleKindLabel(
  AppLocalizations l,
  AppProxyCustomRuleKind kind,
) => switch (kind) {
  AppProxyCustomRuleKind.domain => l.domain,
  AppProxyCustomRuleKind.domainSuffix => l.appProxyCustomRuleDomainSuffix,
  AppProxyCustomRuleKind.domainKeyword => l.appProxyCustomRuleDomainKeyword,
  AppProxyCustomRuleKind.ipCidr => l.appProxyCustomRuleIpCidr,
  AppProxyCustomRuleKind.dstPort => l.appProxyCustomRuleDstPort,
  AppProxyCustomRuleKind.ruleSet => l.ruleSet,
};

bool isAppProxyProfileTarget(AppProxyTarget target) =>
    target.kind == AppProxyTargetKind.group ||
    target.kind == AppProxyTargetKind.node ||
    target.kind == AppProxyTargetKind.profile;

Widget appProxyChevronValue(
  BuildContext context,
  String text, {
  Color? color,
  Widget? leading,
  double maxWidth = 160,
}) => Row(
  mainAxisSize: MainAxisSize.min,
  spacing: 4,
  children: [
    ?leading,
    Flexible(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.listValueStyle.copyWith(color: color),
        ),
      ),
    ),
    const GlyphIcon(AppGlyphs.chevronForward),
  ],
);

Widget appProxyTargetPill(
  BuildContext context, {
  required String label,
  required AppProxyTarget target,
  bool missing = false,
  bool crossSub = false,
  double maxWidth = 140,
  VoidCallback? onPressed,
}) {
  final colors = context.colorScheme;
  final (bg, fg) = missing || target.kind == AppProxyTargetKind.reject
      ? (colors.error.opacity15, colors.error)
      : crossSub
      ? (colors.tertiary.opacity15, colors.tertiary)
      : isAppProxyProfileTarget(target)
      ? (colors.primary.opacity15, colors.primary)
      : (context.raisedSurfaceLevel.colorOf(colors), colors.onSurfaceVariant);
  final chip = ConstrainedBox(
    constraints: BoxConstraints(maxWidth: maxWidth),
    child: TonalChip(
      label: label,
      color: bg,
      foregroundColor: fg,
      onPressed: onPressed,
    ),
  );
  if (onPressed == null) return chip;
  final tip = context.appLocalizations.appProxyTargetPickerTitle;
  return Semantics(
    button: true,
    label: '$tip: $label',
    child: HoverTooltip(message: tip, child: chip),
  );
}

Widget appProxyInlineNotice(
  BuildContext context, {
  required Glyph glyph,
  required String message,
  bool warning = false,
  bool error = false,
  Widget? trailing,
  VoidCallback? onPressed,
}) {
  final colors = context.colorScheme;
  final (bg, fg) = error
      ? (colors.errorContainer, colors.onErrorContainer)
      : warning
      ? (colors.warningContainer, colors.onWarningContainer)
      : (colors.surfaceContainerHigh, colors.onSurfaceVariant);
  const padding = EdgeInsets.symmetric(horizontal: 14, vertical: 10);
  final content = Row(
    spacing: 10,
    children: [
      GlyphIcon(glyph, size: 18, color: fg),
      Expanded(
        child: Text(
          message,
          style: AppTextStyle.subheadline.of(context).copyWith(color: fg),
        ),
      ),
      if (trailing != null)
        trailing
      else if (onPressed != null)
        GlyphIcon(AppGlyphs.chevronForward, size: 16, color: fg),
    ],
  );
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: onPressed == null
        ? DecoratedBox(
            decoration: ShapeDecoration(color: bg, shape: AppShape.xl),
            child: Padding(padding: padding, child: content),
          )
        : PressSurface(
            fill: bg,
            shape: AppShape.xl,
            inkColor: fg,
            padding: padding,
            onPressed: onPressed,
            child: content,
          ),
  );
}

List<Widget> appProxyRouteOptionRows(
  AppLocalizations l, {
  required AppProxyRouteMode routeMode,
  required bool rejectMissing,
  required ValueChanged<AppProxyRouteMode> onRouteModeChanged,
  required ValueChanged<bool> onRejectMissingChanged,
}) => [
  ListItem<AppProxyRouteMode>.options(
    title: Text(l.appProxyRouteMode),
    options: AppProxyRouteMode.values,
    value: routeMode,
    textBuilder: (mode) => appProxyRouteModeLabel(l, mode),
    onChanged: onRouteModeChanged,
  ),
  ListItem.toggle(
    title: Text(l.appProxyRejectIfMissing),
    value: rejectMissing,
    onChanged: onRejectMissingChanged,
  ),
];

class AppProxyDelayBadge extends ConsumerWidget {
  const AppProxyDelayBadge({
    super.key,
    required this.proxyName,
    this.alwaysShowChip = false,
  });

  final String proxyName;
  final bool alwaysShowChip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final delay = ref.watch(delayProvider(proxyName: proxyName));
    final phase = ref.watch(delayTestPhaseProvider(proxyName: proxyName));
    final colors = context.colorScheme;
    if (phase == DelayTestPhase.running) {
      return const ActivityIndicator(size: 14);
    }
    if (phase == DelayTestPhase.queued) {
      return GlyphIcon(
        AppGlyphs.clock,
        size: 14,
        color: colors.onSurfaceVariant.opacity38,
      );
    }
    final text = delay == null
        ? null
        : (delay > 0 ? '$delay ms' : delayFailureText(delay, l));
    final color = delay == null
        ? colors.onSurfaceVariant
        : (colors.delayColor(delay) ?? colors.onSurfaceVariant);
    void test() =>
        ref.read(appProxyActionProvider.notifier).testTargetDelay(proxyName);
    if (text == null && !alwaysShowChip) {
      return HoverTooltip(
        message: l.delayTest,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: test,
          child: GlyphIcon(AppGlyphs.bolt, size: 16, color: color),
        ),
      );
    }
    return HoverTooltip(
      message: l.delayTest,
      child: TonalChip(
        label: text ?? l.delayTest,
        color: color.opacity15,
        foregroundColor: color,
        onPressed: test,
      ),
    );
  }
}
