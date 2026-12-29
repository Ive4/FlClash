import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/tailscale/tailscale_identity.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef TailscaleReconnectUpdater =
    void Function(
      WidgetRef ref,
      String accountId,
      Object? Function(Tailscale) select,
      Tailscale Function(Tailscale) update,
    );

final _suffixSeparators = RegExp(r'[\s,，、;；]+');
final _digits = RegExp(r'^\d+$');

List<String>? parseTailscaleSuffixes(String raw) {
  final result = <String>[];
  for (final token in raw.split(_suffixSeparators)) {
    if (token.trim().isEmpty) continue;
    final normalized = normalizeTailscaleSuffix(token);
    if (!isValidTailscaleSuffix(normalized)) return null;
    if (!result.contains(normalized)) result.add(normalized);
  }
  return result;
}

String? validateTailscaleSuffixesForAccount(
  String raw,
  String accountId,
  List<Tailscale> accounts,
  AppLocalizations l,
) {
  final parsed = parseTailscaleSuffixes(raw);
  if (parsed == null) return l.tailscaleSuffixInvalid;
  if (parsed.isEmpty) return null;
  final candidate = [
    for (final a in accounts)
      if (a.id == accountId) a.copyWith(enable: true, suffixes: parsed) else a,
    if (!accounts.any((a) => a.id == accountId))
      Tailscale(id: accountId, enable: true, suffixes: parsed),
  ];
  for (final conflict in detectTailscaleSuffixConflicts(candidate)) {
    if (conflict.accountIds.contains(accountId)) {
      return l.tailscaleSuffixConflictDesc(conflict.suffix);
    }
  }
  return null;
}

int? parseTailscaleLocalProxyPort(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (!_digits.hasMatch(trimmed)) return -1;
  final port = int.tryParse(trimmed);
  if (port == null || port < 1024 || port > 65535) return -1;
  return port;
}

String? validateTailscaleLocalProxyPort(
  String raw,
  String accountId,
  List<Tailscale> accounts,
  PatchClashConfig clashConfig,
  AppLocalizations l,
) {
  final parsed = parseTailscaleLocalProxyPort(raw);
  if (parsed == null) return null;
  if (parsed < 0) return l.tailscalePortInvalid;
  final candidate = [
    for (final a in accounts)
      if (a.id == accountId)
        a.copyWith(enable: true, localProxyPort: parsed)
      else
        a,
    if (!accounts.any((a) => a.id == accountId))
      Tailscale(id: accountId, enable: true, localProxyPort: parsed),
  ];
  for (final conflict in detectTailscalePortConflicts(candidate, clashConfig)) {
    if (conflict.port == parsed) return l.tailscalePortInUse(parsed);
  }
  return null;
}

class TailscaleRoutingAccessSection extends StatelessWidget {
  const TailscaleRoutingAccessSection({
    super.key,
    required this.accountId,
    required this.onReconnectUpdate,
  });

  final String accountId;
  final TailscaleReconnectUpdater onReconnectUpdate;

  @override
  Widget build(BuildContext context) {
    return generateSection(
      items: [
        _SuffixesItem(accountId: accountId),
        _LocalProxyPortItem(accountId: accountId),
        _AccentColorItem(accountId: accountId),
        if (system.isDesktop)
          _InterfaceNameItem(
            accountId: accountId,
            onReconnectUpdate: onReconnectUpdate,
          ),
        if (system.isLinux)
          _RoutingMarkItem(
            accountId: accountId,
            onReconnectUpdate: onReconnectUpdate,
          ),
      ],
    );
  }
}

class _SuffixesItem extends ConsumerWidget {
  const _SuffixesItem({required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final suffixes = ref.watch(
      tailnetAccountProvider(
        accountId,
      ).select((s) => s?.suffixes ?? const <String>[]),
    );
    final value = suffixes.join(', ');
    return ListItem.input(
      title: Text(l.tailscaleSuffixes),
      trailing: Text(
        value.isEmpty ? l.optional : value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.listValueStyle,
      ),
      dialogTitle: l.tailscaleSuffixes,
      value: value,
      hintText: l.tailscaleSuffixesHint,
      keyboardType: TextInputType.url,
      validator: (text) => validateTailscaleSuffixesForAccount(
        text ?? '',
        accountId,
        ref.read(tailscalesSettingProvider),
        l,
      ),
      onChanged: (input) {
        if (input == null || !context.mounted) return;
        final parsed = parseTailscaleSuffixes(input);
        if (parsed == null) return;
        ref
            .read(setupActionProvider.notifier)
            .updateTailscaleAccess(
              accountId,
              (s) => s.copyWith(suffixes: parsed),
            );
      },
    );
  }
}

class _LocalProxyPortItem extends ConsumerWidget {
  const _LocalProxyPortItem({required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final port = ref.watch(
      tailnetAccountProvider(accountId).select((s) => s?.localProxyPort),
    );
    final value = port == null ? '' : '$port';
    return ListItem.input(
      title: Text(l.tailscaleLocalProxyPort),
      trailing: Text(
        port == null ? l.optional : '127.0.0.1:$port',
        style: context.listValueStyle.toTabular,
      ),
      dialogTitle: l.tailscaleLocalProxyPort,
      value: value,
      hintText: l.tailscaleLocalProxyPortHint,
      keyboardType: TextInputType.number,
      validator: (text) => validateTailscaleLocalProxyPort(
        text ?? '',
        accountId,
        ref.read(tailscalesSettingProvider),
        ref.read(patchClashConfigProvider),
        l,
      ),
      onChanged: (input) {
        if (input == null || !context.mounted) return;
        final parsed = parseTailscaleLocalProxyPort(input);
        if (parsed != null && parsed < 0) return;
        ref
            .read(setupActionProvider.notifier)
            .updateTailscaleAccess(
              accountId,
              (s) => s.copyWith(localProxyPort: parsed),
            );
      },
    );
  }
}

class _AccentColorItem extends ConsumerWidget {
  const _AccentColorItem({required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final selected = ref.watch(
      tailnetAccountProvider(accountId).select((s) => s?.colorIndex ?? 0),
    );
    return ListItem(
      title: Text(l.tailscaleAccentColor),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          for (var i = 0; i < tailscaleAccentCount; i++)
            _AccentSwatch(
              colorIndex: i,
              selected: selected % tailscaleAccentCount == i,
              onPressed: () => ref
                  .read(setupActionProvider.notifier)
                  .updateTailscaleAccess(
                    accountId,
                    (s) => s.copyWith(colorIndex: i),
                  ),
            ),
        ],
      ),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.colorIndex,
    required this.selected,
    required this.onPressed,
  });

  final int colorIndex;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = tailscaleAccentColor(context, colorIndex);
    final ink = color.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    return Semantics(
      button: true,
      selected: selected,
      child: PressSurface(
        shape: AppShape.circle,
        fill: color,
        onPressed: onPressed,
        child: SizedBox.square(
          dimension: 24,
          child: selected
              ? Center(child: GlyphIcon(AppGlyphs.check, size: 14, color: ink))
              : null,
        ),
      ),
    );
  }
}

class _InterfaceNameItem extends ConsumerWidget {
  const _InterfaceNameItem({
    required this.accountId,
    required this.onReconnectUpdate,
  });

  final String accountId;
  final TailscaleReconnectUpdater onReconnectUpdate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final value = ref.watch(
      tailnetAccountProvider(accountId).select((s) => s?.interfaceName ?? ''),
    );
    return ListItem.input(
      title: Text(l.tailscaleInterfaceName),
      trailing: Text(
        value.isEmpty ? l.optional : value,
        style: context.listValueStyle,
      ),
      dialogTitle: l.tailscaleInterfaceName,
      value: value,
      hintText: l.optional,
      onChanged: (input) {
        if (input == null || !context.mounted) return;
        final text = input.trim();
        if (text == value) return;
        onReconnectUpdate(
          ref,
          accountId,
          (s) => s.interfaceName,
          (s) => s.copyWith(interfaceName: text),
        );
      },
    );
  }
}

class _RoutingMarkItem extends ConsumerWidget {
  const _RoutingMarkItem({
    required this.accountId,
    required this.onReconnectUpdate,
  });

  final String accountId;
  final TailscaleReconnectUpdater onReconnectUpdate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final mark = ref.watch(
      tailnetAccountProvider(accountId).select((s) => s?.routingMark),
    );
    final value = mark == null || mark <= 0 ? '' : '$mark';
    return ListItem.input(
      title: Text(l.tailscaleRoutingMark),
      trailing: Text(
        value.isEmpty ? l.optional : value,
        style: context.listValueStyle.toTabular,
      ),
      dialogTitle: l.tailscaleRoutingMark,
      value: value,
      hintText: l.optional,
      keyboardType: TextInputType.number,
      validator: (text) {
        final trimmed = text?.trim() ?? '';
        if (trimmed.isEmpty) return null;
        final parsed = _digits.hasMatch(trimmed) ? int.tryParse(trimmed) : null;
        if (parsed == null || parsed < 1 || parsed > 2147483647) {
          return l.tailscaleRoutingMarkInvalid;
        }
        return null;
      },
      onChanged: (input) {
        if (input == null || !context.mounted) return;
        final trimmed = input.trim();
        final next = trimmed.isEmpty ? null : int.tryParse(trimmed);
        if (next == mark) return;
        onReconnectUpdate(
          ref,
          accountId,
          (s) => s.routingMark,
          (s) => s.copyWith(routingMark: next),
        );
      },
    );
  }
}
