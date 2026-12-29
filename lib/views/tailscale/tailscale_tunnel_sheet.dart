import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'tailscale_identity.dart';

var _tunnelIdCounter = 0;

String _generateTunnelId(Set<String> existingIds) {
  String candidate;
  do {
    _tunnelIdCounter++;
    candidate =
        'tun-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-$_tunnelIdCounter';
  } while (existingIds.contains(candidate));
  return candidate;
}

String tunnelProtocolLabel(TailscaleTunnelNetwork network) => switch (network) {
  TailscaleTunnelNetwork.tcp => 'TCP',
  TailscaleTunnelNetwork.udp => 'UDP',
  TailscaleTunnelNetwork.tcpUdp => 'TCP+UDP',
};

Future<({String accountId, TailscaleTunnel tunnel})?> showTailscaleTunnelSheet(
  BuildContext context, {
  required List<Tailscale> accounts,
  required PatchClashConfig clashConfig,
  String? initialAccountId,
  TailscaleTunnel? existing,
  String? initialTargetHost,
  int? initialTargetPort,
  String? initialName,
}) {
  if (accounts.isEmpty) {
    return Future.value();
  }
  final resolvedAccountId =
      initialAccountId != null &&
          accounts.any((account) => account.id == initialAccountId)
      ? initialAccountId
      : accounts.first.id;
  return showFormSheet<({String accountId, TailscaleTunnel tunnel})>(
    context: context,
    builder: (_) => _TailscaleTunnelSheet(
      accounts: accounts,
      clashConfig: clashConfig,
      initialAccountId: resolvedAccountId,
      existing: existing,
      initialTargetHost: initialTargetHost,
      initialTargetPort: initialTargetPort,
      initialName: initialName,
    ),
  );
}

enum _TunnelField { localPort, targetHost, targetPort }

class _TailscaleTunnelSheet extends StatefulWidget {
  const _TailscaleTunnelSheet({
    required this.accounts,
    required this.clashConfig,
    required this.initialAccountId,
    this.existing,
    this.initialTargetHost,
    this.initialTargetPort,
    this.initialName,
  });

  final List<Tailscale> accounts;
  final PatchClashConfig clashConfig;
  final String initialAccountId;
  final TailscaleTunnel? existing;
  final String? initialTargetHost;
  final int? initialTargetPort;
  final String? initialName;

  @override
  State<_TailscaleTunnelSheet> createState() => _TailscaleTunnelSheetState();
}

class _TailscaleTunnelSheetState extends State<_TailscaleTunnelSheet> {
  late String _accountId;
  late TailscaleTunnelNetwork _network;
  late final TextEditingController _nameController;
  late final TextEditingController _localPortController;
  late final TextEditingController _targetHostController;
  late final TextEditingController _targetPortController;
  var _attempted = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _accountId = widget.initialAccountId;
    _network = existing?.network ?? TailscaleTunnelNetwork.tcp;
    _nameController = TextEditingController(
      text: existing?.name ?? widget.initialName ?? '',
    );
    _localPortController = TextEditingController(
      text: existing == null ? '' : existing.localPort.toString(),
    );
    _targetHostController = TextEditingController(
      text: existing?.targetHost ?? widget.initialTargetHost ?? '',
    );
    final targetPort = existing?.targetPort ?? widget.initialTargetPort;
    _targetPortController = TextEditingController(
      text: targetPort == null ? '' : targetPort.toString(),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _localPortController.dispose();
    _targetHostController.dispose();
    _targetPortController.dispose();
    super.dispose();
  }

  Tailscale get _selectedAccount => widget.accounts.firstWhere(
    (account) => account.id == _accountId,
    orElse: () => widget.accounts.first,
  );

  bool _hasPortConflict(int localPort) {
    final existingId = widget.existing?.id;
    final candidateId = existingId ?? '__pending_tunnel__';
    final candidateTunnel = TailscaleTunnel(
      id: candidateId,
      name: _nameController.text.trim(),
      network: _network,
      localPort: localPort,
      targetHost: _targetHostController.text.trim(),
      targetPort: 1,
    );
    final candidateAccounts = [
      for (final account in widget.accounts)
        if (account.id == _accountId)
          account.copyWith(
            enable: true,
            tunnels: [
              for (final tunnel in account.tunnels)
                if (tunnel.id != existingId) tunnel,
              candidateTunnel,
            ],
          )
        else
          account,
    ];
    final conflicts = detectTailscalePortConflicts(
      candidateAccounts,
      widget.clashConfig,
    );
    for (final conflict in conflicts) {
      if (conflict.port != localPort) continue;
      final otherOwners = conflict.owners.where(
        (owner) =>
            owner.tunnelId != candidateId &&
            (existingId == null || owner.tunnelId != existingId),
      );
      if (otherOwners.isNotEmpty) return true;
    }
    return false;
  }

  ({_TunnelField field, String message})? _issue() {
    final l = context.appLocalizations;
    final localPort = int.tryParse(_localPortController.text.trim());
    if (localPort == null || localPort < 1024 || localPort > 65535) {
      return (field: _TunnelField.localPort, message: l.tailscalePortInvalid);
    }
    if (_hasPortConflict(localPort)) {
      return (
        field: _TunnelField.localPort,
        message: l.tailscalePortInUse(localPort),
      );
    }
    if (_targetHostController.text.trim().isEmpty) {
      return (
        field: _TunnelField.targetHost,
        message: l.emptyTip(l.tailscaleTargetHost),
      );
    }
    final targetPort = int.tryParse(_targetPortController.text.trim());
    if (targetPort == null || targetPort < 1 || targetPort > 65535) {
      return (field: _TunnelField.targetPort, message: l.tailscalePortInvalid);
    }
    return null;
  }

  void _refresh(String _) {
    if (_attempted) setState(() {});
  }

  Future<void> _pickAccount() async {
    final l = context.appLocalizations;
    final choice = await showNestedSheet<String>(
      context,
      builder: (context) => SelectionSheet<String>(
        title: l.tailscaleAccounts,
        sections: [
          SelectionSection(
            items: [for (final account in widget.accounts) account.id],
            subtitleBuilder: (_, id) {
              final account = widget.accounts.firstWhere((a) => a.id == id);
              return account.effectiveOutbound;
            },
          ),
        ],
        labelBuilder: (id) {
          final account = widget.accounts.firstWhere((a) => a.id == id);
          return account.displayName;
        },
        selectedOf: (_) => _accountId,
        onSelected: Navigator.of(context).pop,
      ),
    );
    if (choice == null || !mounted || choice == _accountId) return;
    setState(() => _accountId = choice);
  }

  void _submit() {
    if (_issue() != null) {
      setState(() => _attempted = true);
      return;
    }
    final existingIds = {
      for (final account in widget.accounts)
        for (final tunnel in account.tunnels) tunnel.id,
    };
    final existing = widget.existing;
    final tunnel = TailscaleTunnel(
      id: existing?.id ?? _generateTunnelId(existingIds),
      name: _nameController.text.trim(),
      network: _network,
      localPort: int.parse(_localPortController.text.trim()),
      targetHost: _targetHostController.text.trim(),
      targetPort: int.parse(_targetPortController.text.trim()),
      enable: existing?.enable ?? true,
    );
    Navigator.of(context).pop((accountId: _accountId, tunnel: tunnel));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final issue = _attempted ? _issue() : null;
    final canPickAccount =
        widget.existing == null && widget.accounts.length > 1;
    final account = _selectedAccount;
    return FormPage(
      title: widget.existing == null
          ? l.tailscaleAddTunnel
          : l.tailscaleEditTunnel,
      onSave: _submit,
      error: issue?.message,
      children: [
        generateSection(
          items: [
            FormRow(
              title: l.tailscaleAccounts,
              leading: TailscaleAccountDot(colorIndex: account.colorIndex),
              onPressed: canPickAccount
                  ? () => unawaited(_pickAccount())
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  Flexible(
                    child: Text(
                      account.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.listValueStyle,
                    ),
                  ),
                  if (canPickAccount) const GlyphIcon(AppGlyphs.chevronForward),
                ],
              ),
            ),
            FormRow(
              title: l.tailscaleTunnelName,
              trailing: FormRowTextField(
                controller: _nameController,
                autofocus: widget.existing == null,
                hintText: l.optional,
                textInputAction: TextInputAction.next,
                onChanged: _refresh,
              ),
            ),
          ],
        ),
        ListHeader(title: l.tailscaleTunnelProtocol),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.listInsets.margin,
            vertical: segmentedControlOverhangY,
          ),
          child: SegmentedControl<TailscaleTunnelNetwork>(
            segments: [
              for (final network in TailscaleTunnelNetwork.values)
                (network, tunnelProtocolLabel(network)),
            ],
            value: _network,
            onChanged: (value) => setState(() => _network = value),
          ),
        ),
        generateSection(
          items: [
            FormRow(
              title: l.tailscaleLocalPort,
              invalid: issue?.field == _TunnelField.localPort,
              trailing: FormRowTextField(
                controller: _localPortController,
                hintText: '127.0.0.1:1024-65535',
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textInputAction: TextInputAction.next,
                onChanged: _refresh,
              ),
            ),
            FormRow(
              title: l.tailscaleTargetHost,
              invalid: issue?.field == _TunnelField.targetHost,
              trailing: FormRowTextField(
                controller: _targetHostController,
                hintText: '100.64.0.1',
                keyboardType: TextInputType.url,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                onChanged: _refresh,
              ),
            ),
            FormRow(
              title: l.tailscaleTargetPort,
              invalid: issue?.field == _TunnelField.targetPort,
              trailing: FormRowTextField(
                controller: _targetPortController,
                hintText: '1-65535',
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textInputAction: TextInputAction.done,
                onChanged: _refresh,
                onFieldSubmitted: (_) => _submit(),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
