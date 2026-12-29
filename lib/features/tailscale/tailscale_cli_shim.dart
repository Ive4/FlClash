import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fl_clash/common/tailscale/tailscale_shim_installer.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:path/path.dart' as p;

import 'tailscale_diagnostics.dart';

typedef TailscaleCliPing =
    Future<MeshPingResult> Function(
      String accountId,
      String ip, {
      required Duration timeout,
    });

typedef TailscaleCliCommandHandler =
    Future<TailscaleCliResult> Function(
      List<String> args, {
      String? requestedAccount,
    });

@immutable
final class TailscaleCliSnapshot {
  const TailscaleCliSnapshot({
    required this.accounts,
    required this.statuses,
    required this.tunEnabled,
  });

  final List<Tailscale> accounts;
  final Map<String, MeshStatus?> statuses;
  final bool tunEnabled;
}

@immutable
final class TailscaleCliResult {
  const TailscaleCliResult({
    this.exitCode = 0,
    this.stdout = '',
    this.stderr = '',
  });

  final int exitCode;
  final String stdout;
  final String stderr;
}

final class _ParsedArgs {
  const _ParsedArgs({
    required this.command,
    required this.rest,
    required this.json,
    required this.ipv4Only,
    required this.ipv6Only,
    required this.firstOnly,
    required this.includePeers,
    required this.includeSelf,
    required this.activeOnly,
    required this.account,
    required this.pingCount,
    required this.pingTimeout,
  });

  final String command;
  final List<String> rest;
  final bool json;
  final bool ipv4Only;
  final bool ipv6Only;
  final bool firstOnly;
  final bool includePeers;
  final bool includeSelf;
  final bool activeOnly;
  final String? account;
  final int pingCount;
  final Duration pingTimeout;
}

const _unsupportedCommands = {
  'up',
  'down',
  'login',
  'logout',
  'set',
  'switch',
  'serve',
  'funnel',
};

const _cliUsage = '''FlClash Tailscale CLI compatibility shim

Supported commands:
  status [--json] [--peers=false] [--self=false] [--active]
  ip [-4|-6|-1] [peer]
  whois [--json] <ip[:port]>
  ping [-c count] [--timeout duration] <target>
  exit-node list
  version [--json]
''';

TailscaleCliResult _err(String stderr) =>
    TailscaleCliResult(exitCode: 1, stderr: stderr);

Future<TailscaleCliResult> evaluateTailscaleCli(
  List<String> args, {
  required TailscaleCliSnapshot snapshot,
  String? requestedAccount,
  TailscaleCliPing? pingPeer,
}) async {
  final parsed = _parseArgs(args);
  final selector = _trimOrNull(parsed.account) ?? _trimOrNull(requestedAccount);
  final command = parsed.command;

  if (command == 'help') {
    return const TailscaleCliResult(stdout: _cliUsage);
  }
  if (command == 'version') {
    return _versionResult(parsed.json);
  }
  if (_unsupportedCommands.contains(command)) {
    return _err(
      'Command "$command" is managed in FlClash; use the FlClash Tailscale page.\n',
    );
  }

  final enabled = [
    for (final account in snapshot.accounts)
      if (account.enable) account,
  ];
  final selected = _selectPrimaryAccount(enabled, snapshot.statuses, selector);
  if (selector != null && selected == null) {
    return _err('Tailscale account "$selector" not found.\n');
  }
  final scoped = selector != null
      ? (selected == null ? const <Tailscale>[] : [selected])
      : enabled;

  return switch (command) {
    'status' => _statusResult(parsed, snapshot, scoped, selected),
    'ip' => _ipResult(parsed, snapshot.statuses, scoped, selected),
    'whois' => _whoisResult(parsed, snapshot.statuses, scoped),
    'ping' => _pingResult(parsed, snapshot.statuses, scoped, pingPeer),
    'exit-node' => _exitNodeResult(parsed, snapshot.statuses, scoped),
    _ => _err('Unsupported Tailscale command: $command\n$_cliUsage'),
  };
}

_ParsedArgs _parseArgs(List<String> args) {
  var command = '';
  final rest = <String>[];
  var json = false;
  var ipv4Only = false;
  var ipv6Only = false;
  var firstOnly = false;
  var includePeers = true;
  var includeSelf = true;
  var activeOnly = false;
  String? account;
  var pingCount = 1;
  var pingTimeout = const Duration(seconds: 5);

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--json') {
      json = true;
    } else if (arg == '--version' || arg == '-V') {
      command = 'version';
    } else if (arg == '--help' || arg == '-h') {
      command = 'help';
    } else if (arg == '-4') {
      ipv4Only = true;
    } else if (arg == '-6') {
      ipv6Only = true;
    } else if (arg == '-1') {
      firstOnly = true;
    } else if (arg == '--peers') {
      includePeers = true;
    } else if (arg.startsWith('--peers=')) {
      includePeers = arg.substring('--peers='.length).toLowerCase() != 'false';
    } else if (arg == '--self') {
      includeSelf = true;
    } else if (arg.startsWith('--self=')) {
      includeSelf = arg.substring('--self='.length).toLowerCase() != 'false';
    } else if (arg == '--active') {
      activeOnly = true;
    } else if (arg == '--socket') {
      if (i + 1 < args.length) i++;
    } else if (arg.startsWith('--socket=')) {
      continue;
    } else if (arg == '--account' || arg == '--tailnet') {
      if (i + 1 < args.length) account = args[++i];
    } else if (arg.startsWith('--account=')) {
      account = arg.substring('--account='.length);
    } else if (arg.startsWith('--tailnet=')) {
      account = arg.substring('--tailnet='.length);
    } else if (arg == '-c' && i + 1 < args.length) {
      pingCount = int.tryParse(args[++i]) ?? 1;
    } else if (arg.startsWith('-c=')) {
      pingCount = int.tryParse(arg.substring('-c='.length)) ?? 1;
    } else if (arg == '--timeout' && i + 1 < args.length) {
      pingTimeout = _parseDuration(args[++i]) ?? pingTimeout;
    } else if (arg.startsWith('--timeout=')) {
      pingTimeout =
          _parseDuration(arg.substring('--timeout='.length)) ?? pingTimeout;
    } else if (command.isEmpty && !arg.startsWith('-')) {
      command = arg;
    } else if (!arg.startsWith('-') ||
        command == 'whois' ||
        command == 'ping') {
      rest.add(arg);
    }
  }
  return _ParsedArgs(
    command: command.isEmpty ? 'help' : command,
    rest: rest,
    json: json,
    ipv4Only: ipv4Only,
    ipv6Only: ipv6Only,
    firstOnly: firstOnly,
    includePeers: includePeers,
    includeSelf: includeSelf,
    activeOnly: activeOnly,
    account: account,
    pingCount: pingCount.clamp(1, 20),
    pingTimeout: pingTimeout,
  );
}

TailscaleCliResult _versionResult(bool json) {
  if (json) {
    return TailscaleCliResult(
      stdout:
          '${jsonEncode({'majorMinorPatch': tailscaleShimVersion, 'short': tailscaleShimVersion, 'gitCommit': 'flclash-shim'})}\n',
    );
  }
  return const TailscaleCliResult(
    stdout: '$tailscaleShimVersion\n  tailscale commit: flclash-shim\n',
  );
}

Tailscale? _selectPrimaryAccount(
  List<Tailscale> enabled,
  Map<String, MeshStatus?> statuses,
  String? selector,
) {
  if (enabled.isEmpty) return null;
  if (selector != null) {
    final lower = selector.toLowerCase();
    for (final account in enabled) {
      if (account.id.toLowerCase() == lower ||
          account.displayName.toLowerCase() == lower) {
        return account;
      }
    }
    return null;
  }
  for (final account in enabled) {
    if (account.id == defaultTailscaleAccountId &&
        statuses[account.id]?.state == MeshState.running) {
      return account;
    }
  }
  for (final account in enabled) {
    if (statuses[account.id]?.state == MeshState.running) return account;
  }
  return primaryTailscaleOf(enabled);
}

String _backendState(MeshStatus? status) => switch (status?.state) {
  MeshState.running => 'Running',
  MeshState.starting => 'Starting',
  MeshState.needsLogin => 'NeedsLogin',
  MeshState.needsApproval => 'NeedsMachineAuth',
  MeshState.stopped || MeshState.failed || null => 'Stopped',
};

List<String> _bareIps(MeshPeer peer) => [
  for (final addr in peer.addrs)
    if (_stripCidr(addr) case final ip when ip.isNotEmpty) ip,
];

String _stripCidr(String addr) {
  final slash = addr.indexOf('/');
  return (slash < 0 ? addr : addr.substring(0, slash)).trim();
}

String _ensureTrailingDot(String dnsName) {
  final trimmed = dnsName.trim();
  if (trimmed.isEmpty) return '';
  return trimmed.endsWith('.') ? trimmed : '$trimmed.';
}

String _trimTrailingDot(String value) {
  var result = value.trim();
  while (result.endsWith('.')) {
    result = result.substring(0, result.length - 1);
  }
  return result;
}

String? _trimOrNull(String? value) {
  final trimmed = value?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

Map<String, Object?> _peerJson(
  MeshPeer peer, {
  required bool isSelf,
  required bool isExitNode,
  required String tailnetName,
}) {
  final ips = _bareIps(peer);
  return {
    'ID': peer.id,
    'PublicKey': '',
    'HostName': peer.name,
    'DNSName': _ensureTrailingDot(peer.dnsName),
    'OS': peer.os,
    'TailscaleIPs': ips,
    'AllowedIPs': [
      for (final ip in ips) '$ip/${ip.contains(':') ? 128 : 32}',
      ...peer.routes,
    ],
    'PrimaryRoutes': peer.routes,
    'Online': isSelf || peer.online,
    'Active': isSelf || peer.online,
    'ExitNode': isExitNode,
    'ExitNodeOption': peer.exitOption,
    'RxBytes': peer.rx,
    'TxBytes': peer.tx,
    if (tailnetName.isNotEmpty) 'TailnetName': tailnetName,
  };
}

TailscaleCliResult _statusResult(
  _ParsedArgs parsed,
  TailscaleCliSnapshot snapshot,
  List<Tailscale> scoped,
  Tailscale? primary,
) {
  final primaryStatus = primary == null ? null : snapshot.statuses[primary.id];
  final backendState = _backendState(primaryStatus);
  final magicSuffix = tailnetMagicDnsSuffix(primaryStatus) ?? '';
  final own = primaryStatus?.own;
  final ownDns = _trimTrailingDot(own?.dnsName ?? '');

  if (parsed.json) {
    final peersMap = <String, Object?>{};
    if (parsed.includePeers) {
      for (final account in scoped) {
        final status = snapshot.statuses[account.id];
        if (status == null || status.state != MeshState.running) continue;
        for (final peer in status.peers) {
          if (parsed.activeOnly && !peer.online) continue;
          final key = peersMap.containsKey(peer.id)
              ? '${account.id}:${peer.id}'
              : peer.id;
          peersMap[key] = _peerJson(
            peer,
            isSelf: false,
            isExitNode: status.exitNode == peer.id,
            tailnetName: status.name,
          );
        }
      }
    }
    final payload = <String, Object?>{
      'Version': tailscaleShimVersion,
      'TUN': snapshot.tunEnabled,
      'BackendState': backendState,
      'AuthURL': primaryStatus?.loginUrl ?? '',
      'TailscaleIPs': own == null ? null : _bareIps(own),
      'Self': parsed.includeSelf && own != null
          ? _peerJson(
              own,
              isSelf: true,
              isExitNode: false,
              tailnetName: primaryStatus?.name ?? '',
            )
          : null,
      'MagicDNSSuffix': magicSuffix,
      'CertDomains': ownDns.isEmpty ? const <String>[] : [ownDns],
      'Peer': peersMap,
      'User': const <String, Object?>{},
      'CurrentTailnet': primaryStatus != null && primaryStatus.name.isNotEmpty
          ? {
              'Name': primaryStatus.name,
              'MagicDNSSuffix': magicSuffix,
              'MagicDNSEnabled': magicSuffix.isNotEmpty,
            }
          : null,
    };
    return TailscaleCliResult(stdout: '${jsonEncode(payload)}\n');
  }

  if (backendState != 'Running') return _err('Tailscale is stopped.\n');
  final lines = <String>[];
  void appendLine(MeshPeer peer, MeshStatus status, {required bool isSelf}) {
    final ip = _bareIps(peer).firstOrNull ?? '-';
    final name = status.nameOf(peer);
    final state = isSelf
        ? '-'
        : status.exitNode == peer.id
        ? 'active; exit node'
        : peer.online
        ? 'active'
        : 'offline';
    lines.add(
      '${ip.padRight(16)}  ${name.padRight(24)}  ${status.name.padRight(16)}  ${peer.os.padRight(8)}  $state',
    );
  }

  if (parsed.includeSelf && own != null && primaryStatus != null) {
    appendLine(own, primaryStatus, isSelf: true);
  }
  if (parsed.includePeers) {
    for (final account in scoped) {
      final status = snapshot.statuses[account.id];
      if (status == null || status.state != MeshState.running) continue;
      for (final peer in status.peers) {
        if (parsed.activeOnly && !peer.online) continue;
        appendLine(peer, status, isSelf: false);
      }
    }
  }
  return TailscaleCliResult(
    stdout: lines.isEmpty ? '' : '${lines.join('\n')}\n',
  );
}

({Tailscale account, MeshStatus status, MeshPeer peer})? _findNode(
  String query, {
  required List<Tailscale> accounts,
  required Map<String, MeshStatus?> statuses,
}) {
  final needle = _trimTrailingDot(query).toLowerCase();
  if (needle.isEmpty) return null;
  for (final account in accounts) {
    final status = statuses[account.id];
    if (status == null || status.state != MeshState.running) continue;
    final nodes = [?status.own, ...status.peers];
    for (final peer in nodes) {
      if (_bareIps(peer).any((ip) => ip.toLowerCase() == needle) ||
          _trimTrailingDot(peer.dnsName).toLowerCase() == needle ||
          status.nameOf(peer).toLowerCase() == needle ||
          peer.name.toLowerCase() == needle) {
        return (account: account, status: status, peer: peer);
      }
    }
  }
  return null;
}

TailscaleCliResult _ipResult(
  _ParsedArgs parsed,
  Map<String, MeshStatus?> statuses,
  List<Tailscale> scoped,
  Tailscale? primary,
) {
  final primaryStatus = primary == null ? null : statuses[primary.id];
  if (primaryStatus?.state != MeshState.running) {
    return _err('Tailscale is stopped.\n');
  }
  final target = parsed.rest.firstOrNull;
  final peer = target == null
      ? primaryStatus!.own
      : _findNode(target, accounts: scoped, statuses: statuses)?.peer;
  if (peer == null) {
    return _err(
      target == null
          ? 'no current Tailscale IPs\n'
          : 'no peer found for "$target"\n',
    );
  }
  var ips = _bareIps(peer);
  if (parsed.ipv4Only && !parsed.ipv6Only) {
    ips = [
      for (final ip in ips)
        if (!ip.contains(':')) ip,
    ];
  } else if (parsed.ipv6Only && !parsed.ipv4Only) {
    ips = [
      for (final ip in ips)
        if (ip.contains(':')) ip,
    ];
  }
  if (parsed.firstOnly && ips.isNotEmpty) ips = [ips.first];
  if (ips.isEmpty) return _err('no matching Tailscale IPs\n');
  return TailscaleCliResult(stdout: '${ips.join('\n')}\n');
}

String _stripPort(String raw) {
  final trimmed = raw.trim();
  if (trimmed.startsWith('[')) {
    final close = trimmed.indexOf(']');
    if (close > 1) return trimmed.substring(1, close);
  }
  final firstColon = trimmed.indexOf(':');
  final lastColon = trimmed.lastIndexOf(':');
  if (firstColon >= 0 && firstColon == lastColon) {
    return trimmed.substring(0, lastColon);
  }
  return trimmed;
}

TailscaleCliResult _whoisResult(
  _ParsedArgs parsed,
  Map<String, MeshStatus?> statuses,
  List<Tailscale> scoped,
) {
  final raw = parsed.rest.firstOrNull;
  if (raw == null || raw.isEmpty) {
    return _err('usage: tailscale whois <ip[:port]>\n');
  }
  final match = _findNode(
    _stripPort(raw),
    accounts: scoped,
    statuses: statuses,
  );
  if (match == null) return _err('no node found for "$raw"\n');
  final (:status, :peer, account: _) = match;
  if (parsed.json) {
    final payload = {
      'Node': {
        'ID': peer.id,
        'Name': _ensureTrailingDot(peer.dnsName),
        'ComputedName': status.nameOf(peer),
        'Hostinfo': {'Hostname': peer.name, 'OS': peer.os},
        'Addresses': peer.addrs,
        'Online': peer.online,
      },
      'UserProfile': {'LoginName': status.name, 'DisplayName': status.name},
    };
    return TailscaleCliResult(stdout: '${jsonEncode(payload)}\n');
  }
  return TailscaleCliResult(
    stdout:
        'Machine:\n  Name: ${status.nameOf(peer)}\n  ID: ${peer.id}\n  Addresses: ${_bareIps(peer).join(', ')}\n  OS: ${peer.os}\n',
  );
}

Future<TailscaleCliResult> _pingResult(
  _ParsedArgs parsed,
  Map<String, MeshStatus?> statuses,
  List<Tailscale> scoped,
  TailscaleCliPing? pingPeer,
) async {
  final target = parsed.rest.firstOrNull;
  if (target == null || target.isEmpty) {
    return _err('usage: tailscale ping <target>\n');
  }
  if (pingPeer == null) return _err('ping unavailable\n');
  final match = _findNode(target, accounts: scoped, statuses: statuses);
  if (match == null) return _err('no peer found for "$target"\n');
  final ips = _bareIps(match.peer);
  final ip = ips.firstWhere(
    (item) => !item.contains(':'),
    orElse: () => ips.firstOrNull ?? '',
  );
  if (ip.isEmpty) return _err('peer has no IP address\n');
  final lines = <String>[];
  try {
    for (var i = 0; i < parsed.pingCount; i++) {
      final result = await pingPeer(
        match.account.id,
        ip,
        timeout: parsed.pingTimeout,
      );
      final via = result.via.isNotEmpty ? result.via : result.path.name;
      lines.add(
        'pong from ${match.status.nameOf(match.peer)} ($ip) via $via in ${result.latency.inMilliseconds}ms',
      );
    }
    return TailscaleCliResult(stdout: '${lines.join('\n')}\n');
  } catch (error) {
    return _err('$error\n');
  }
}

TailscaleCliResult _exitNodeResult(
  _ParsedArgs parsed,
  Map<String, MeshStatus?> statuses,
  List<Tailscale> scoped,
) {
  if (parsed.rest.firstOrNull != 'list') {
    return _err('usage: tailscale exit-node list\n');
  }
  final lines = <String>[];
  for (final account in scoped) {
    final status = statuses[account.id];
    if (status == null || status.state != MeshState.running) continue;
    for (final peer in status.peers) {
      if (!peer.exitOption) continue;
      final ip = _bareIps(peer).firstOrNull ?? '-';
      final state = status.exitNode == peer.id
          ? 'selected'
          : peer.online
          ? '-'
          : 'offline';
      lines.add(
        '${ip.padRight(16)}  ${status.nameOf(peer).padRight(24)}  $state',
      );
    }
  }
  return TailscaleCliResult(
    stdout: lines.isEmpty ? '' : '${lines.join('\n')}\n',
  );
}

Duration? _parseDuration(String raw) {
  final trimmed = raw.trim().toLowerCase();
  if (trimmed.endsWith('ms')) {
    final v = int.tryParse(trimmed.substring(0, trimmed.length - 2));
    return v != null && v > 0 ? Duration(milliseconds: v) : null;
  }
  if (trimmed.endsWith('s')) {
    final v = double.tryParse(trimmed.substring(0, trimmed.length - 1));
    return v != null && v > 0
        ? Duration(milliseconds: (v * 1000).round())
        : null;
  }
  final v = int.tryParse(trimmed);
  return v != null && v > 0 ? Duration(seconds: v) : null;
}

bool _constantTimeEqual(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

final class TailscaleCliServer {
  static const _maxBodyBytes = 64 * 1024;

  TailscaleCliServer._({
    required HttpServer server,
    required String token,
    required File endpointFile,
    required String endpointContent,
    required TailscaleCliCommandHandler onCommand,
  }) : _server = server,
       _token = token,
       _endpointFile = endpointFile,
       _endpointContent = endpointContent,
       _onCommand = onCommand;

  final HttpServer _server;
  final String _token;
  final File _endpointFile;
  final String _endpointContent;
  final TailscaleCliCommandHandler _onCommand;
  Future<void>? _closing;

  int get port => _server.port;

  String get endpointPath => _endpointFile.path;

  static Future<TailscaleCliServer> start({
    required String endpointDir,
    required TailscaleCliCommandHandler onCommand,
  }) async {
    final dir = Directory(endpointDir);
    await dir.create(recursive: true);
    if (!Platform.isWindows) {
      await Process.run('/bin/chmod', ['0700', dir.path]);
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final random = Random.secure();
    final token = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final content = 'http://127.0.0.1:${server.port}/v1/cli\n$token\n';
    final endpointFile = File(p.join(dir.path, tailscaleShimEndpointFileName));
    final tempFile = File('${endpointFile.path}.$pid.tmp');
    try {
      await tempFile.writeAsString(content, flush: true);
      if (!Platform.isWindows) {
        await Process.run('/bin/chmod', ['0600', tempFile.path]);
      }
      await tempFile.rename(endpointFile.path);
    } catch (_) {
      await tempFile.delete().then((_) {}, onError: (_) {});
      await server.close(force: true);
      rethrow;
    }
    final instance = TailscaleCliServer._(
      server: server,
      token: token,
      endpointFile: endpointFile,
      endpointContent: content,
      onCommand: onCommand,
    );
    server.listen((request) => instance._serve(request), onError: (_) {});
    return instance;
  }

  void _serve(HttpRequest request) {
    unawaited(
      _handle(request).catchError(
        (Object _) => request.response.close().catchError((Object _) {}),
      ),
    );
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    response.headers
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..contentType = ContentType.text;
    if (request.method != 'POST' || request.uri.path != '/v1/cli') {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final auth = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final expected = 'Bearer $_token';
    if (!_constantTimeEqual(auth, expected)) {
      response.statusCode = HttpStatus.unauthorized;
      await response.close();
      return;
    }
    final bytes = <int>[];
    await for (final chunk in request) {
      bytes.addAll(chunk);
      if (bytes.length > _maxBodyBytes) {
        response.statusCode = HttpStatus.requestEntityTooLarge;
        await response.close();
        return;
      }
    }
    final raw = utf8.decode(bytes, allowMalformed: true);
    final args = raw.isEmpty
        ? const <String>[]
        : const LineSplitter().convert(raw);
    final requestedAccount = request.headers.value('x-flclash-tailnet');
    final result = await _onCommand(args, requestedAccount: requestedAccount);
    if (result.exitCode == 0) {
      response.statusCode = HttpStatus.ok;
      response.write(result.stdout);
    } else {
      response.statusCode = 422;
      response.write(result.stderr.isNotEmpty ? result.stderr : result.stdout);
    }
    await response.close();
  }

  Future<void> close() => _closing ??= _closeInternal();

  Future<void> _closeInternal() async {
    try {
      if (await _endpointFile.exists()) {
        final current = await _endpointFile.readAsString();
        if (current == _endpointContent) {
          await _endpointFile.delete();
        }
      }
    } on FileSystemException {
      // File was already replaced or removed.
    }
    await _server.close(force: true);
  }
}
