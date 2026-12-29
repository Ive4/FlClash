import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/features/tailscale/tailscale.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tailscale_identity.dart';

enum TailscaleSnippetKind { pac, sshConfig, shellEnv }

Future<void> showTailscaleSnippetsSheet(
  BuildContext context, {
  required TailscaleSnippetKind kind,
  required List<Tailscale> accounts,
  required Map<String, MeshStatus?> statuses,
  required int fallbackMixedPort,
}) {
  return showNestedSheet<void>(
    context,
    builder: (_) => _TailscaleSnippetsSheet(
      kind: kind,
      accounts: accounts,
      statuses: statuses,
      fallbackMixedPort: fallbackMixedPort,
    ),
  );
}

class _TailscaleSnippetsSheet extends ConsumerStatefulWidget {
  const _TailscaleSnippetsSheet({
    required this.kind,
    required this.accounts,
    required this.statuses,
    required this.fallbackMixedPort,
  });

  final TailscaleSnippetKind kind;
  final List<Tailscale> accounts;
  final Map<String, MeshStatus?> statuses;
  final int fallbackMixedPort;

  @override
  ConsumerState<_TailscaleSnippetsSheet> createState() =>
      _TailscaleSnippetsSheetState();
}

class _TailscaleSnippetsSheetState
    extends ConsumerState<_TailscaleSnippetsSheet> {
  late String? _selectedAccountId;

  @override
  void initState() {
    super.initState();
    _selectedAccountId = widget.accounts.firstOrNull?.id;
  }

  Tailscale? get _selectedAccount {
    final id = _selectedAccountId;
    if (id == null) return widget.accounts.firstOrNull;
    for (final account in widget.accounts) {
      if (account.id == id) return account;
    }
    return widget.accounts.firstOrNull;
  }

  String _title(BuildContext context) {
    final l = context.appLocalizations;
    return switch (widget.kind) {
      TailscaleSnippetKind.pac => l.tailscalePacScript,
      TailscaleSnippetKind.sshConfig => l.tailscaleSshConfig,
      TailscaleSnippetKind.shellEnv => l.tailscaleShellEnv,
    };
  }

  String _buildCode(Map<String, MeshStatus?> statuses) {
    return switch (widget.kind) {
      TailscaleSnippetKind.pac => generateTailscalePacScript(
        accounts: widget.accounts,
        fallbackMixedPort: widget.fallbackMixedPort,
      ),
      TailscaleSnippetKind.sshConfig => generateTailscaleSshConfig(
        accounts: widget.accounts,
        statuses: statuses,
        fallbackMixedPort: widget.fallbackMixedPort,
      ),
      TailscaleSnippetKind.shellEnv => switch (_selectedAccount) {
        final account? => generateTailscaleShellEnv(
          account: account,
          fallbackMixedPort: widget.fallbackMixedPort,
        ),
        null => '',
      },
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final statuses = widget.kind == TailscaleSnippetKind.sshConfig
        ? {
            for (final account in widget.accounts)
              account.id:
                  ref.watch(
                    tailnetStatusForProvider(
                      account.id,
                    ).select((value) => value.current),
                  ) ??
                  widget.statuses[account.id],
          }
        : widget.statuses;
    final code = _buildCode(statuses);
    final selected = _selectedAccount;
    final showAccountPicker =
        widget.kind == TailscaleSnippetKind.shellEnv &&
        widget.accounts.length > 1 &&
        selected != null;
    final margin = context.listInsets.margin;
    return DetailSheet(
      title: _title(context),
      child: SectionsView(
        bottom: margin,
        children: [
          if (showAccountPicker)
            generateSection(
              items: [
                ListItem<String>.options(
                  leading: TailscaleAccountDot(colorIndex: selected.colorIndex),
                  title: Text(l.tailscaleAccounts),
                  value: selected.id,
                  options: [for (final account in widget.accounts) account.id],
                  textBuilder: (id) => widget.accounts
                      .firstWhere((account) => account.id == id)
                      .displayName,
                  onChanged: (value) {
                    if (value != _selectedAccountId) {
                      setState(() => _selectedAccountId = value);
                    }
                  },
                ),
              ],
            ),
          if (showAccountPicker) const ListSectionGap(),
          Card(
            shape: AppShape.all(AppCorner.lg),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: code.isEmpty
                  ? Text(
                      l.none,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SelectionArea(
                        child: Text(
                          code,
                          style: AppTextStyle.footnote
                              .of(context)
                              .toJetBrainsMono
                              .copyWith(color: context.colorScheme.onSurface),
                        ),
                      ),
                    ),
            ),
          ),
          const ListSectionGap(),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton.icon(
              onPressed: code.isEmpty
                  ? null
                  : () => unawaited(dialogs.copy(code)),
              icon: const GlyphIcon(AppGlyphs.copy, fill: 1),
              label: Text(l.copy),
            ),
          ),
        ],
      ),
    );
  }
}
