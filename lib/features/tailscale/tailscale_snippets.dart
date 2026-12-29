import 'package:fl_clash/common/tailscale/tailscale_routing.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/models/models.dart';

import 'tailscale_diagnostics.dart';

int _effectiveProxyPort(Tailscale account, int fallbackMixedPort) {
  final port = account.localProxyPort;
  if (port != null && port >= 1 && port <= 65535) return port;
  if (fallbackMixedPort >= 1 && fallbackMixedPort <= 65535) {
    return fallbackMixedPort;
  }
  return defaultMixedPort;
}

Set<String> _conflictingSuffixes(List<Tailscale> accounts) {
  final blocked = <String>{};
  for (final conflict in detectTailscaleSuffixConflicts(accounts)) {
    blocked.add(conflict.suffix);
    if (conflict.relatedSuffix case final related?) {
      blocked.add(related);
    }
  }
  return blocked;
}

String generateTailscalePacScript({
  required List<Tailscale> accounts,
  required int fallbackMixedPort,
}) {
  final blocked = _conflictingSuffixes(accounts);
  final lines = <String>[
    'function FindProxyForURL(url, host) {',
    '  var h = host.toLowerCase();',
  ];
  for (final account in accounts) {
    if (!account.enable) continue;
    final port = _effectiveProxyPort(account, fallbackMixedPort);
    final seen = <String>{};
    for (final raw in account.suffixes) {
      final suffix = normalizeTailscaleSuffix(raw);
      if (!isValidTailscaleSuffix(suffix) ||
          blocked.contains(suffix) ||
          !seen.add(suffix)) {
        continue;
      }
      lines.add('  if (h === "$suffix" || dnsDomainIs(h, ".$suffix")) {');
      lines.add(
        '    return "PROXY 127.0.0.1:$port; SOCKS5 127.0.0.1:$port; DIRECT";',
      );
      lines.add('  }');
    }
  }
  lines.add('  return "DIRECT";');
  lines.add('}');
  return lines.join('\n');
}

String generateTailscaleSshConfig({
  required List<Tailscale> accounts,
  required Map<String, MeshStatus?> statuses,
  required int fallbackMixedPort,
}) {
  final blocked = _conflictingSuffixes(accounts);
  final blocks = <String>[];
  final seenHosts = <String>{};
  for (final account in accounts) {
    if (!account.enable) continue;
    final port = _effectiveProxyPort(account, fallbackMixedPort);
    final status = statuses[account.id];
    final suffixes = <String>[];
    for (final raw in account.suffixes) {
      final suffix = normalizeTailscaleSuffix(raw);
      if (isValidTailscaleSuffix(suffix) &&
          !blocked.contains(suffix) &&
          !suffixes.contains(suffix)) {
        suffixes.add(suffix);
      }
    }
    if (suffixes.isEmpty) {
      final magic = tailnetMagicDnsSuffix(status);
      if (magic != null && !blocked.contains(magic)) {
        suffixes.add(magic);
      }
    }
    for (final suffix in suffixes) {
      final pattern = '*.$suffix';
      if (!seenHosts.add(pattern)) continue;
      blocks.add(
        [
          '# ${account.displayName} ($suffix)',
          'Host $pattern',
          '  ProxyCommand nc -X 5 -x 127.0.0.1:$port %h %p',
        ].join('\n'),
      );
    }
    if (status == null) continue;
    for (final peer in status.peers) {
      final host = _peerTargetHost(peer);
      if (host.isEmpty) continue;
      final alias = status.nameOf(peer).trim().toLowerCase();
      if (alias.isEmpty ||
          alias.contains(RegExp(r'\s')) ||
          !seenHosts.add(alias)) {
        continue;
      }
      blocks.add(
        [
          '# ${account.displayName} peer',
          'Host $alias',
          '  HostName $host',
          '  ProxyCommand nc -X 5 -x 127.0.0.1:$port %h %p',
        ].join('\n'),
      );
    }
  }
  return blocks.join('\n\n');
}

String generatePeerSshCommand({
  required Tailscale account,
  required MeshPeer peer,
  required MeshStatus status,
  required int fallbackMixedPort,
  String? user,
}) {
  final port = _effectiveProxyPort(account, fallbackMixedPort);
  final host = _peerTargetHost(peer, fallback: status.nameOf(peer));
  final trimmedUser = user?.trim() ?? '';
  final target = trimmedUser.isNotEmpty ? '$trimmedUser@$host' : host;
  return "ssh -o ProxyCommand='nc -X 5 -x 127.0.0.1:$port %h %p' $target";
}

String generateTailscaleShellEnv({
  required Tailscale account,
  required int fallbackMixedPort,
}) {
  final port = _effectiveProxyPort(account, fallbackMixedPort);
  return [
    'export HTTP_PROXY="http://127.0.0.1:$port"',
    'export HTTPS_PROXY="http://127.0.0.1:$port"',
    'export ALL_PROXY="socks5h://127.0.0.1:$port"',
    'export http_proxy="\$HTTP_PROXY"',
    'export https_proxy="\$HTTPS_PROXY"',
    'export all_proxy="\$ALL_PROXY"',
  ].join('\n');
}

String _peerTargetHost(MeshPeer peer, {String fallback = ''}) {
  var dns = peer.dnsName.trim();
  while (dns.endsWith('.')) {
    dns = dns.substring(0, dns.length - 1);
  }
  if (dns.isNotEmpty) return dns;
  final addr = peer.addrs.firstOrNull?.trim() ?? '';
  if (addr.isNotEmpty) {
    final slash = addr.indexOf('/');
    return slash < 0 ? addr : addr.substring(0, slash);
  }
  final name = peer.name.trim();
  if (name.isNotEmpty) return name;
  return fallback.trim();
}
