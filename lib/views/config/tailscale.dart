import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/widgets/tailnet_hero.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tailscale_devices.dart';

part 'tailscale_inbound.dart';
part 'tailscale_status.dart';

String _effectiveAccountId(WidgetRef ref, String? accountId) =>
    accountId ?? ref.watch(tailscaleSettingProvider.select((s) => s.id));

bool _tunEnabled(WidgetRef ref, bool? isAndroid) =>
    (isAndroid ?? system.isAndroid)
    ? ref.watch(vpnSettingProvider.select((s) => s.enable))
    : ref.watch(patchClashConfigProvider.select((s) => s.tun.enable));

Future<void> _updateTailscale(
  WidgetRef ref,
  String accountId,
  Object Function(Tailscale) select,
  Tailscale Function(Tailscale) update, {
  TailnetPick? pick,
}) {
  final context = ref.context;
  final l = context.appLocalizations;
  return ref
      .read(setupActionProvider.notifier)
      .updateTailnet(
        select,
        update,
        accountId: accountId,
        pick: pick,
        confirm: (state, disabling, identity) async {
          if (!context.mounted) return false;
          final joining =
              state == MeshState.needsLogin ||
              state == MeshState.needsApproval ||
              state == MeshState.starting;
          final text = disabling
              ? l.tailnetStopTip
              : [
                  if (joining)
                    l.tailnetJoinAgain
                  else if (state == MeshState.running)
                    l.tailnetReconnectTip
                  else
                    l.tailnetMayInterrupt,
                  if (identity && !joining) l.tailnetSignInAgain,
                ].join(' ');
          return await dialogs.showMessage(
                context: context,
                title: disabling ? l.tailnetTurnOff : l.tailnetChange,
                message: TextSpan(text: text),
                confirmText: disabling
                    ? l.turnOff
                    : state == MeshState.running
                    ? l.tailnetReconnect
                    : l.save,
                destructive: disabling,
              ) ==
              true;
        },
      );
}

ConfigToggleItem _tailscaleToggle({
  Widget? leading,
  required String accountId,
  required ConfigLabel title,
  required bool Function(Tailscale state) select,
  required Tailscale Function(Tailscale state, bool value) update,
}) {
  return ConfigToggleItem(
    leading: leading,
    title: title,
    selector: tailnetAccountProvider(
      accountId,
    ).select((s) => s != null && select(s)),
    onChanged: (ref, value) =>
        _updateTailscale(ref, accountId, select, (s) => update(s, value)),
  );
}

/// The Core refuses the whole config for any other scheme.
String? validateControlUrl(String? value, AppLocalizations appLocalizations) {
  return httpUri(value ?? '') != null
      ? null
      : appLocalizations.urlTip(appLocalizations.controlServer);
}

({Record identity, bool retiresKey, CoreApi api, String? rpcId})? _runningNode(
  WidgetRef ref,
  String accountId,
  MeshStatus? status,
) {
  final active = appliedTailnetFor(accountId);
  if (active == null ||
      !active.enable ||
      status == null ||
      status.state != MeshState.running) {
    return null;
  }
  final core = ref.read(coreHandlerProvider);
  final rpcId = tailnetRpcId(ref.read(tailscalesSettingProvider), accountId);
  return (
    identity: (active.registration, status.localNode, core.session),
    retiresKey: active.authKey.isNotEmpty && !active.ephemeral,
    api: core.api,
    rpcId: rpcId,
  );
}

Future<void> _confirmAndSignOut(
  BuildContext context,
  WidgetRef ref,
  String accountId,
) async {
  final l = context.appLocalizations;
  final statusProvider = tailnetStatusForProvider(accountId);
  final node = _runningNode(ref, accountId, ref.read(statusProvider).current);
  if (node == null) return;
  late final ProviderSubscription<AsyncValue<MeshStatus?>> watch;
  watch = ref.listenManual(statusProvider, (_, next) {
    if (_runningNode(ref, accountId, next.current) != node) watch.close();
  });
  try {
    final confirmed = await dialogs.showMessage(
      context: context,
      title: l.signOut,
      message: TextSpan(
        text: [
          l.signOutTailscaleTip,
          if (node.retiresKey) l.signOutAuthKeyTip,
        ].join('\n\n'),
      ),
      confirmText: l.signOut,
      destructive: true,
    );
    if (confirmed != true ||
        !context.mounted ||
        watch.closed ||
        _runningNode(ref, accountId, watch.read().current) != node) {
      return;
    }
  } finally {
    watch.close();
  }
  try {
    await node.api.logoutTailnet(id: node.rpcId);
  } catch (error) {
    dialogs.showBanner(compactError(error), level: BannerLevel.error);
  }
}

Future<void> _confirmAndDelete(
  BuildContext context,
  WidgetRef ref,
  Tailscale account, {
  bool popAfter = false,
}) async {
  final l = context.appLocalizations;
  final confirmed = await dialogs.showMessage(
    context: context,
    title: l.tailscaleDeleteAccount,
    message: TextSpan(
      text: l.tailscaleDeleteAccountConfirm(account.displayName),
    ),
    confirmText: l.delete,
    destructive: true,
  );
  if (confirmed != true || !context.mounted) return;
  await ref
      .read(setupActionProvider.notifier)
      .removeTailscaleAccount(account.id);
  if (popAfter && context.mounted) Navigator.of(context).pop();
}

Future<void> _addAccount(BuildContext context, WidgetRef ref) async {
  final existing = ref.read(tailscalesSettingProvider);
  final created = await showFormSheet<Tailscale>(
    context: context,
    builder: (_) => _AddTailscaleAccountSheet(
      existingIds: {for (final a in existing) a.id},
      existingOutbounds: {for (final a in existing) a.effectiveOutbound},
    ),
  );
  if (created == null || !context.mounted) return;
  ref.read(tailscalesSettingProvider.notifier).addAccount(created);
}

class TailscaleEntry extends StatelessWidget {
  const TailscaleEntry({super.key});

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      title: Text(context.appLocalizations.tailscale),
      leading: const GlyphIcon(AppGlyphs.computer),
      widget: const TailscaleView(),
    );
  }
}

class TailscaleView extends ConsumerWidget {
  const TailscaleView({super.key, this.isAndroid});

  final bool? isAndroid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final accounts = ref.watch(tailscalesSettingProvider);
    final tun = _tunEnabled(ref, isAndroid);
    final enabledCount = accounts.where((a) => a.enable).length;
    final notes = [
      if (!tun) l.meshTunOffNote,
      if (enabledCount >= 2) l.tailscaleMultiRoutingNote,
    ];
    final footer = notes.isEmpty ? null : notes.join('\n');
    return Scaffold(
      title: l.tailscale,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.addCircle,
          tooltip: l.tailscaleAddAccount,
          onPressed: () => unawaited(_addAccount(context, ref)),
        ),
      ],
      body: SectionsView(
        bottom: context.listInsets.margin,
        children: [
          generateSection(
            title: l.tailscaleAccounts,
            footer: footer,
            last: true,
            items: accounts.isEmpty
                ? [
                    ListItem(
                      leading: const GlyphIcon(AppGlyphs.computer),
                      title: Text(l.tailscaleNoAccounts),
                      onTap: () => unawaited(_addAccount(context, ref)),
                    ),
                  ]
                : [
                    for (final account in accounts)
                      _AccountRow(
                        key: ValueKey(account.id),
                        account: account,
                        isAndroid: isAndroid,
                      ),
                  ],
          ),
        ],
      ),
    );
  }
}

class _AccountRow extends ConsumerWidget {
  const _AccountRow({super.key, required this.account, this.isAndroid});

  final Tailscale account;
  final bool? isAndroid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final phase = ref.watch(tailnetPhaseForProvider(account.id));
    final status = ref.watch(tailnetStatusForProvider(account.id)).current;
    final running = account.enable && status?.state == MeshState.running;
    final subtitleParts = [
      account.effectiveOutbound,
      if (status != null && status.name.isNotEmpty) status.name,
      if (account.enable) phase.label,
    ];
    void openSettings() => unawaited(
      pushNestedPage<void>(
        context,
        TailscaleAccountView(accountId: account.id, isAndroid: isAndroid),
      ),
    );
    return ContextMenuRegion(
      menuItems: [
        PopupMenuItem(
          glyph: AppGlyphs.radar,
          label: l.status,
          onPressed: () => unawaited(
            pushNestedPage<void>(context, TailnetView(accountId: account.id)),
          ),
        ),
        PopupMenuItem(
          glyph: AppGlyphs.settings,
          label: l.settings,
          onPressed: openSettings,
        ),
        if (running)
          PopupMenuItem(
            glyph: AppGlyphs.account,
            label: l.signOut,
            onPressed: () =>
                unawaited(_confirmAndSignOut(context, ref, account.id)),
          ),
        PopupMenuItem(
          danger: true,
          glyph: AppGlyphs.delete,
          label: l.delete,
          onPressed: () => unawaited(_confirmAndDelete(context, ref, account)),
        ),
      ],
      child: ListItem(
        leading: _AccountLeading(
          phase: phase,
          ring: context.raisedSurfaceLevel.colorOf(context.colorScheme),
        ),
        title: Text(account.displayName),
        subtitle: Text(subtitleParts.join(' · ')),
        trailing: Switch(
          value: account.enable,
          onChanged: (value) => unawaited(
            _updateTailscale(
              ref,
              account.id,
              (s) => s.enable,
              (s) => s.copyWith(enable: value),
            ),
          ),
        ),
        onTap: openSettings,
      ),
    );
  }
}

class _AccountLeading extends StatelessWidget {
  const _AccountLeading({required this.phase, required this.ring});

  final TailnetPhase phase;
  final Color ring;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 28,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        const Center(child: GlyphIcon(AppGlyphs.computer)),
        Positioned.fill(
          child: TailnetBadge(phase: phase, ring: ring),
        ),
      ],
    ),
  );
}

class TailscaleAccountView extends ConsumerWidget {
  const TailscaleAccountView({
    super.key,
    required this.accountId,
    this.isAndroid,
  });

  final String accountId;
  final bool? isAndroid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final title = ref.watch(
      tailnetAccountProvider(accountId).select((s) => s?.displayName),
    );
    if (title == null) {
      return Scaffold(title: l.tailscale, body: const SizedBox.shrink());
    }
    return Scaffold(
      title: title,
      body: SectionsView(
        bottom: context.listInsets.margin,
        children: [
          Consumer(
            builder: (context, ref, _) => generateSection(
              footer: _tunEnabled(ref, isAndroid) ? null : l.meshTunOffNote,
              items: [
                _tailscaleToggle(
                  accountId: accountId,
                  leading: const GlyphIcon(AppGlyphs.computer),
                  title: (l) => l.enableTailscale,
                  select: (s) => s.enable,
                  update: (s, value) => s.copyWith(enable: value),
                ),
                if (ref.watch(tailnetLiveForProvider(accountId)))
                  _StatusItem(accountId: accountId),
              ],
            ),
          ),
          _TailnetProxy(accountId: accountId),
          generateSection(
            title: l.tailscaleAccounts,
            items: [
              _AccountTextItem(accountId: accountId, field: _EditField.name),
              _AccountTextItem(
                accountId: accountId,
                field: _EditField.outbound,
              ),
              _AccountTextItem(
                accountId: accountId,
                field: _EditField.stateDir,
              ),
            ],
          ),
          generateSection(
            title: l.tailnetThisDevice,
            items: [
              _ServerOrName(accountId: accountId, hostname: true),
              _tailscaleToggle(
                accountId: accountId,
                title: (l) => l.ephemeralDevice,
                select: (s) => s.ephemeral,
                update: (s, value) => s.copyWith(ephemeral: value),
              ),
            ],
          ),
          generateSection(
            title: l.tailnetRouting,
            footer: l.tailscaleAutoClaimIpDesc,
            items: [
              _tailscaleToggle(
                accountId: accountId,
                title: (l) => l.acceptSubnetRoutes,
                select: (s) => s.acceptRoutes,
                update: (s, value) => s.copyWith(acceptRoutes: value),
              ),
              _tailscaleToggle(
                accountId: accountId,
                title: (l) => l.tailscaleAutoClaimIp,
                select: (s) => s.autoClaimIp,
                update: (s, value) => s.copyWith(autoClaimIp: value),
              ),
              _tailscaleToggle(
                accountId: accountId,
                title: (l) => l.exitNodeLanAccess,
                select: (s) => s.exitNodeAllowLanAccess,
                update: (s, value) => s.copyWith(exitNodeAllowLanAccess: value),
              ),
            ],
          ),
          _InboundPortsSection(accountId: accountId),
          generateSection(
            title: l.signIn,
            items: [
              _ServerOrName(accountId: accountId, hostname: false),
              _AuthKeyItem(accountId: accountId),
            ],
          ),
          _SignOutSection(accountId: accountId),
        ],
      ),
    );
  }
}

class _StatusItem extends ConsumerWidget {
  const _StatusItem({required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(tailnetPhaseForProvider(accountId));
    final color = switch (phase) {
      TailnetPhase.needsLogin ||
      TailnetPhase.needsApproval => context.colorScheme.warning,
      TailnetPhase.failed => context.colorScheme.error,
      _ => null,
    };
    return ListItem.open(
      title: Text(context.appLocalizations.status),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Text(
            phase.label,
            style: context.listValueStyle.copyWith(color: color),
          ),
          const GlyphIcon(AppGlyphs.chevronForward),
        ],
      ),
      widget: TailnetView(accountId: accountId, fromSettings: true),
    );
  }
}

class _TailnetProxy extends ConsumerWidget {
  const _TailnetProxy({required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final id = ref.watch(currentProfileIdProvider);
    final profile = id == null ? null : ref.watch(profileProvider(id));
    final name = profile?.overrides.dialerProxyFor(accountId);
    final data = name == null ? null : ref.watch(tailnetTargetsProvider(id!));
    final missing = name != null && data?.value?.contains(name) == false;
    final style = context.listValueStyle.copyWith(
      color: missing ? context.colorScheme.error : null,
    );
    final label = TooltipLabel(name ?? l.direct, style: style, maxLines: 1);
    final row = ListItem(
      title: Text(l.tailnetProxy),
      onTap: profile == null ? null : () => _choose(ref, profile),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: label),
          const GlyphIcon(AppGlyphs.chevronForward),
        ],
      ),
    );
    return generateSection(
      footer: profile == null
          ? l.tailnetProxyNoProfile
          : l.tailnetProxyNote(profile.realLabel),
      items: [profile == null ? Opacity(opacity: 0.38, child: row) : row],
    );
  }

  Future<void> _choose(WidgetRef ref, Profile profile) async {
    final context = ref.context;
    final l = context.appLocalizations;
    final id = profile.id;
    final name = profile.overrides.dialerProxyFor(accountId) ?? '';
    final targets = tailnetTargetsProvider(id);
    if (ref.read(targets).hasError) ref.invalidate(targets);
    final hold = ref.listenManual(targets, (_, _) {});
    final selected = ref.listenManual(
      currentProfileIdProvider,
      (_, _) => hold.close(),
    );
    final exists = ref.listenManual(profilesProvider, (_, rows) {
      if (rows.getProfile(id) == null) hold.close();
    });
    try {
      final choice = await showNestedSheet<String>(
        context,
        builder: (context) => Consumer(
          builder: (_, ref, _) {
            final data = ref.watch(targets);
            final names = data.value;
            return SelectionSheet<String>(
              title: l.tailnetProxy,
              loadingStatus: data.isLoading
                  ? const NullStatus(
                      illustration: NullStatusIllustration.proxies,
                    )
                  : null,
              sections: [
                SelectionSection(
                  items: const [''],
                  subtitleBuilder: (_, _) => data.hasError ? l.error : null,
                ),
                if (names != null)
                  for (final (label, items) in [
                    (l.proxyGroup, names.groups),
                    (l.proxies, names.nodes),
                  ])
                    SelectionSection(
                      label: label,
                      items: items.keys.toList(),
                      subtitleBuilder: (_, key) => items[key],
                    ),
              ],
              labelBuilder: (value) => value.isEmpty ? l.direct : value,
              selectedOf: (_) => name,
              onSelected: Navigator.of(context).pop,
            );
          },
        ),
      );
      if (choice == null || choice == name || hold.closed || !context.mounted) {
        return;
      }
      await _updateTailscale(
        ref,
        accountId,
        (s) => s.enable,
        (s) => s,
        pick: (
          profile: profile,
          name: choice.isEmpty ? null : choice,
          valid: () => context.mounted && !hold.closed,
        ),
      );
    } finally {
      hold.close();
      selected.close();
      exists.close();
    }
  }
}

class _ServerOrName extends ConsumerWidget {
  const _ServerOrName({required this.accountId, required this.hostname});

  final String accountId;
  final bool hostname;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    String select(Tailscale s) => hostname ? s.hostname : s.controlUrl;
    final value = ref.watch(
      tailnetAccountProvider(
        accountId,
      ).select((s) => s == null ? '' : select(s)),
    );
    final title = hostname ? l.deviceName : l.controlServer;
    final name = hostname
        ? ref.watch(tailnetDefaultHostnameProvider).value
        : null;
    final hint = !hostname
        ? l.optionalUsesOfficialControl
        : name == null || name.isEmpty
        ? l.optional
        : l.optionalUsesNamed(name);
    final empty = hostname ? name ?? l.optional : l.tailnetOfficial;
    return ListItem.input(
      title: Text(title),
      trailing: Text(
        value.isEmpty ? empty : value,
        style: context.listValueStyle,
      ),
      dialogTitle: title,
      value: value,
      hintText: hint,
      keyboardType: hostname ? null : TextInputType.url,
      validator: (text) {
        final input = text?.trim() ?? '';
        if (input.isEmpty) return null;
        return hostname ? validateHost(input, l) : validateControlUrl(input, l);
      },
      onChanged: (input) {
        final current = ref.read(tailnetAccountProvider(accountId));
        if (input == null ||
            current == null ||
            !context.mounted ||
            select(current) != value) {
          return;
        }
        final text = input.trim();
        _updateTailscale(
          ref,
          accountId,
          select,
          (s) => hostname
              ? s.copyWith(hostname: text)
              : s.copyWith(controlUrl: text),
        );
      },
    );
  }
}

class _SignOutSection extends ConsumerWidget {
  const _SignOutSection({required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final account = ref.watch(tailnetAccountProvider(accountId));
    if (account == null) return const SizedBox.shrink();
    final running =
        account.enable &&
        ref.watch(
              tailnetStatusForProvider(
                accountId,
              ).select((v) => v.current?.state),
            ) ==
            MeshState.running;
    return generateSection(
      last: true,
      items: [
        if (running)
          ListItem(
            title: Text(
              l.signOut,
              style: TextStyle(color: context.colorScheme.error),
            ),
            onTap: () => unawaited(_confirmAndSignOut(context, ref, accountId)),
          ),
        ListItem(
          title: Text(
            l.tailscaleDeleteAccount,
            style: TextStyle(color: context.colorScheme.error),
          ),
          onTap: () => unawaited(
            _confirmAndDelete(context, ref, account, popAfter: true),
          ),
        ),
      ],
    );
  }
}

class _AuthKeyItem extends ConsumerWidget {
  const _AuthKeyItem({required this.accountId});

  final String accountId;

  Future<void> _edit(BuildContext context, WidgetRef ref, String value) async {
    final result = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: context.appLocalizations.authKey,
        value: value,
        hintText: context.appLocalizations.optional,
        obscureText: true,
      ),
    );
    if (result == null ||
        !context.mounted ||
        ref.read(tailnetAccountProvider(accountId))?.authKey != value) {
      return;
    }
    await _updateTailscale(
      ref,
      accountId,
      (s) => s.authKey,
      (state) => state.copyWith(authKey: result.trim()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authKey = ref.watch(
      tailnetAccountProvider(accountId).select((state) => state?.authKey ?? ''),
    );
    return ListItem(
      title: Text(context.appLocalizations.authKey),
      trailing: Text(
        authKey.isEmpty ? context.appLocalizations.tailnetBrowser : '••••••••',
        style: context.listValueStyle,
      ),
      onTap: () => unawaited(_edit(context, ref, authKey)),
    );
  }
}
