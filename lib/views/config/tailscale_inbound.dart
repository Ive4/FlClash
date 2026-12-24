part of 'tailscale.dart';

class _InboundPortsSection extends StatelessWidget {
  const _InboundPortsSection({required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return generateSection(
      title: l.tailnetInboundPorts,
      footer: l.tailnetInboundPortsNote,
      items: [
        _InboundPortsRow(accountId: accountId, udp: false),
        _InboundPortsRow(accountId: accountId, udp: true),
      ],
    );
  }
}

final _portSeparators = RegExp(r'[\s,，、]+');
final _digits = RegExp(r'^\d+$');

List<int>? _parsePorts(String text) {
  final ports = <int>{};
  for (final word in text.split(_portSeparators)) {
    if (word.isEmpty) continue;
    final port = _digits.hasMatch(word) ? int.tryParse(word) : null;
    if (port == null || port < 1 || port > 65535) return null;
    ports.add(port);
  }
  return ports.toList();
}

class _InboundPortsRow extends ConsumerWidget {
  const _InboundPortsRow({required this.accountId, required this.udp});

  final String accountId;
  final bool udp;

  String _select(Tailscale s) =>
      (udp ? s.inbound.udp : s.inbound.tcp).join(', ');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final value = ref.watch(
      tailnetAccountProvider(
        accountId,
      ).select((s) => s == null ? '' : _select(s)),
    );
    final title = udp ? 'UDP' : 'TCP';
    return ListItem.input(
      title: Text(title),
      trailing: Text(
        value.isEmpty ? l.none : value,
        style: context.listValueStyle,
      ),
      dialogTitle: title,
      value: value,
      hintText: l.tailnetInboundPortInvalid,
      keyboardType: TextInputType.phone,
      validator: (text) => switch (_parsePorts(text ?? '')) {
        null => l.tailnetInboundPortInvalid,
        // TCP 1 is the node's PeerAPI; the Core refuses a table that lists it.
        final ports when !udp && ports.contains(1) =>
          l.tailnetInboundTcpReserved,
        _ => null,
      },
      onChanged: (input) {
        final ports = input == null ? null : _parsePorts(input);
        final current = ref.read(tailnetAccountProvider(accountId));
        if (ports == null ||
            current == null ||
            !context.mounted ||
            _select(current) != value) {
          return;
        }
        // Not through _updateTailscale: the node stays up, so there is nothing to confirm.
        ref
            .read(tailscalesSettingProvider.notifier)
            .updateAccount(
              accountId,
              (s) => s.copyWith(
                inbound: udp
                    ? s.inbound.copyWith(udp: ports)
                    : s.inbound.copyWith(tcp: ports),
              ),
            );
      },
    );
  }
}

String _slugifyAccountId(String name) {
  final slug = name
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '-')
      .replaceAll(RegExp(r'^[-_]+|[-_]+$'), '');
  return slug.length <= 64 ? slug : slug.substring(0, 64);
}

String _defaultOutboundFor(String id) => id == defaultTailscaleAccountId
    ? tailscaleOutbound
    : '$tailscaleOutbound-${id.toUpperCase()}';

String? _validateOutbound(
  String raw,
  String accountId,
  Set<String> otherOutbounds,
  AppLocalizations l,
) {
  final effective = raw.isEmpty ? _defaultOutboundFor(accountId) : raw;
  if (reservedTailscaleOutbounds.contains(effective.toUpperCase()) ||
      otherOutbounds.contains(effective)) {
    return l.tailscaleOutboundDuplicate;
  }
  return null;
}

enum _AccountField { id, outbound, controlUrl, hostname }

class _AddTailscaleAccountSheet extends StatefulWidget {
  const _AddTailscaleAccountSheet({
    required this.existingIds,
    required this.existingOutbounds,
  });

  final Set<String> existingIds;
  final Set<String> existingOutbounds;

  @override
  State<_AddTailscaleAccountSheet> createState() =>
      _AddTailscaleAccountSheetState();
}

class _AddTailscaleAccountSheetState extends State<_AddTailscaleAccountSheet> {
  final _nameController = TextEditingController();
  final _idController = TextEditingController();
  final _outboundController = TextEditingController();
  final _controlUrlController = TextEditingController();
  final _hostnameController = TextEditingController();
  final _authKeyController = TextEditingController();
  var _idTouched = false;
  var _outboundTouched = false;
  var _autoClaimIp = true;
  var _attempted = false;

  @override
  void dispose() {
    _nameController.dispose();
    _idController.dispose();
    _outboundController.dispose();
    _controlUrlController.dispose();
    _hostnameController.dispose();
    _authKeyController.dispose();
    super.dispose();
  }

  ({_AccountField field, String message})? _issue() {
    final l = context.appLocalizations;
    final id = _idController.text.trim();
    if (!tailscaleAccountIdPattern.hasMatch(id)) {
      return (field: _AccountField.id, message: l.tailscaleAccountIdInvalid);
    }
    if (widget.existingIds.contains(id)) {
      return (field: _AccountField.id, message: l.tailscaleAccountIdDuplicate);
    }
    final outboundError = _validateOutbound(
      _outboundController.text.trim(),
      id,
      widget.existingOutbounds,
      l,
    );
    if (outboundError != null) {
      return (field: _AccountField.outbound, message: outboundError);
    }
    final controlUrl = _controlUrlController.text.trim();
    if (controlUrl.isNotEmpty) {
      final err = validateControlUrl(controlUrl, l);
      if (err != null) return (field: _AccountField.controlUrl, message: err);
    }
    final hostname = _hostnameController.text.trim();
    if (hostname.isNotEmpty) {
      final err = validateHost(hostname, l);
      if (err != null) return (field: _AccountField.hostname, message: err);
    }
    return null;
  }

  void _onNameChanged(String value) {
    if (!_idTouched) {
      final slug = _slugifyAccountId(value);
      _idController.text = slug;
      if (!_outboundTouched) {
        _outboundController.text = slug.isEmpty
            ? ''
            : _defaultOutboundFor(slug);
      }
    }
    if (_attempted) setState(() {});
  }

  void _onIdChanged(String value) {
    _idTouched = true;
    if (!_outboundTouched) {
      final id = value.trim();
      _outboundController.text = id.isEmpty ? '' : _defaultOutboundFor(id);
    }
    if (_attempted) setState(() {});
  }

  void _refresh(String _) {
    if (_attempted) setState(() {});
  }

  void _submit() {
    if (_issue() != null) {
      setState(() => _attempted = true);
      return;
    }
    final id = _idController.text.trim();
    final rawOutbound = _outboundController.text.trim();
    Navigator.of(context).pop(
      Tailscale(
        id: id,
        label: _nameController.text.trim(),
        outbound: rawOutbound.isEmpty ? _defaultOutboundFor(id) : rawOutbound,
        controlUrl: _controlUrlController.text.trim(),
        hostname: _hostnameController.text.trim(),
        authKey: _authKeyController.text.trim(),
        autoClaimIp: _autoClaimIp,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final issue = _attempted ? _issue() : null;
    return FormPage(
      title: l.tailscaleAddAccount,
      onSave: _submit,
      error: issue?.message,
      children: [
        generateSection(
          items: [
            FormRow(
              title: l.tailscaleAccountName,
              trailing: FormRowTextField(
                controller: _nameController,
                autofocus: true,
                hintText: l.optional,
                textInputAction: TextInputAction.next,
                onChanged: _onNameChanged,
              ),
            ),
            FormRow(
              title: l.tailscaleAccountId,
              invalid: issue?.field == _AccountField.id,
              trailing: FormRowTextField(
                controller: _idController,
                hintText: l.tailscaleAccountIdHint,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                onChanged: _onIdChanged,
              ),
            ),
            FormRow(
              title: l.tailscaleOutboundName,
              invalid: issue?.field == _AccountField.outbound,
              trailing: FormRowTextField(
                controller: _outboundController,
                hintText: '$tailscaleOutbound-WORK',
                autocorrect: false,
                textInputAction: TextInputAction.next,
                onChanged: (_) {
                  _outboundTouched = true;
                  if (_attempted) setState(() {});
                },
              ),
            ),
          ],
        ),
        generateSection(
          footer: l.tailscaleAutoClaimIpDesc,
          items: [
            FormRow(
              title: l.controlServer,
              invalid: issue?.field == _AccountField.controlUrl,
              trailing: FormRowTextField(
                controller: _controlUrlController,
                hintText: l.optionalUsesOfficialControl,
                keyboardType: TextInputType.url,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                onChanged: _refresh,
              ),
            ),
            FormRow(
              title: l.deviceName,
              invalid: issue?.field == _AccountField.hostname,
              trailing: FormRowTextField(
                controller: _hostnameController,
                hintText: l.optional,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                onChanged: _refresh,
              ),
            ),
            FormRow(
              title: l.authKey,
              trailing: FormRowSecretTextField(
                controller: _authKeyController,
                hintText: l.optional,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
              ),
            ),
            FormRow(
              title: l.tailscaleAutoClaimIp,
              onPressed: () => setState(() => _autoClaimIp = !_autoClaimIp),
              trailing: Switch(
                value: _autoClaimIp,
                onChanged: (value) => setState(() => _autoClaimIp = value),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

enum _EditField { name, outbound, stateDir }

class _AccountTextItem extends ConsumerWidget {
  const _AccountTextItem({required this.accountId, required this.field});

  final String accountId;
  final _EditField field;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final account = ref.watch(tailnetAccountProvider(accountId));
    if (account == null) return const SizedBox.shrink();
    final (title, value, shown, hint) = switch (field) {
      _EditField.name => (
        l.tailscaleAccountName,
        account.label,
        account.label.isEmpty ? l.optional : account.label,
        l.optional,
      ),
      _EditField.outbound => (
        l.tailscaleOutboundName,
        account.effectiveOutbound,
        account.effectiveOutbound,
        _defaultOutboundFor(account.id),
      ),
      _EditField.stateDir => (
        l.tailscaleStateDir,
        account.stateDir,
        account.effectiveStateDir,
        account.effectiveStateDir,
      ),
    };
    return ListItem.input(
      title: Text(title),
      trailing: Text(shown, style: context.listValueStyle),
      dialogTitle: title,
      value: value,
      hintText: hint,
      validator: field == _EditField.outbound
          ? (text) => _validateOutbound(text?.trim() ?? '', accountId, {
              for (final a in ref.read(tailscalesSettingProvider))
                if (a.id != accountId) a.effectiveOutbound,
            }, l)
          : null,
      onChanged: (input) {
        if (input == null || !context.mounted) return;
        final text = input.trim();
        switch (field) {
          case _EditField.name:
            if (text == account.label) return;
            ref
                .read(tailscalesSettingProvider.notifier)
                .updateAccount(accountId, (s) => s.copyWith(label: text));
          case _EditField.outbound:
            final next = text.isEmpty ? _defaultOutboundFor(accountId) : text;
            if (next == account.effectiveOutbound) return;
            _updateTailscale(
              ref,
              accountId,
              (s) => s.outbound,
              (s) => s.copyWith(outbound: next),
            );
          case _EditField.stateDir:
            if (text == account.stateDir) return;
            _updateTailscale(
              ref,
              accountId,
              (s) => s.stateDir,
              (s) => s.copyWith(stateDir: text),
            );
        }
      },
    );
  }
}
