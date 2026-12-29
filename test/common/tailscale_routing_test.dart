import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/features/tailscale/tailscale.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('suffix normalization and validation', () {
    test('normalizes whitespace, leading +./., trailing dot, and case', () {
      expect(normalizeTailscaleSuffix('  +.Acme.TS.Net.  '), 'acme.ts.net');
      expect(normalizeTailscaleSuffix('..corp.internal...'), 'corp.internal');
      expect(normalizeTailscaleSuffix(''), '');
    });

    test('validates DNS suffixes and rejects unsafe forms', () {
      expect(isValidTailscaleSuffix('acme.ts.net'), isTrue);
      expect(isValidTailscaleSuffix('sub-1.corp.internal'), isTrue);
      expect(isValidTailscaleSuffix(''), isFalse);
      expect(isValidTailscaleSuffix('localhost'), isFalse);
      expect(isValidTailscaleSuffix('*.ts.net'), isFalse);
      expect(isValidTailscaleSuffix('+.ts.net'), isFalse);
      expect(isValidTailscaleSuffix('acme..ts.net'), isFalse);
      expect(isValidTailscaleSuffix('Acme.ts.net'), isFalse);
      expect(isValidTailscaleSuffix('acme.ts.net.'), isFalse);
      expect(isValidTailscaleSuffix('bad host.ts.net'), isFalse);
      expect(isValidTailscaleSuffix('-bad.ts.net'), isFalse);
      expect(isValidTailscaleSuffix('bad-.ts.net'), isFalse);
    });

    test('checks DNS-safe Tailscale outbound names', () {
      expect(isDnsSafeTailscaleOutbound('TAILSCALE'), isTrue);
      expect(isDnsSafeTailscaleOutbound('TAILSCALE-WORK'), isTrue);
      expect(isDnsSafeTailscaleOutbound(''), isFalse);
      expect(isDnsSafeTailscaleOutbound('BAD OUTBOUND'), isFalse);
      expect(isDnsSafeTailscaleOutbound('BAD\tOUT'), isFalse);
      expect(isDnsSafeTailscaleOutbound('BAD\nOUT'), isFalse);
      expect(isDnsSafeTailscaleOutbound('BAD,OUT'), isFalse);
    });

    test('derives MagicDNS suffix from own dnsName or falls back to name', () {
      const fromOwn = MeshStatus(
        state: MeshState.running,
        name: 'fallback.ts.net',
        own: MeshPeer(id: '1', name: 'mac', dnsName: 'mac.tail1234.ts.net.'),
      );
      expect(tailnetMagicDnsSuffix(fromOwn), 'tail1234.ts.net');

      const fromName = MeshStatus(
        state: MeshState.running,
        name: 'corp.ts.net.',
      );
      expect(tailnetMagicDnsSuffix(fromName), 'corp.ts.net');
      expect(tailnetMagicDnsSuffix(null), isNull);
    });
  });

  group('conflict and drift detection', () {
    test('detects exact duplicate and parent/child suffix overlaps', () {
      const accounts = [
        Tailscale(
          id: 'home',
          enable: true,
          suffixes: ['TS.NET.', 'shared.internal'],
        ),
        Tailscale(
          id: 'work',
          enable: true,
          suffixes: ['acme.ts.net', '+.shared.internal'],
        ),
        Tailscale(
          id: 'disabled',
          enable: false,
          suffixes: ['shared.internal', 'ts.net'],
        ),
      ];
      final conflicts = detectTailscaleSuffixConflicts(accounts);
      expect(
        conflicts,
        containsAll([
          const TailscaleSuffixConflict(
            suffix: 'shared.internal',
            accountIds: ['home', 'work'],
            reason: TailscaleSuffixConflictReason.duplicate,
          ),
          const TailscaleSuffixConflict(
            suffix: 'acme.ts.net',
            relatedSuffix: 'ts.net',
            accountIds: ['home', 'work'],
            reason: TailscaleSuffixConflictReason.overlap,
          ),
        ]),
      );
      expect(conflicts, hasLength(2));
    });

    test('ignores parent/child suffixes within the same account', () {
      const accounts = [
        Tailscale(
          id: 'work',
          enable: true,
          suffixes: ['ts.net', 'acme.ts.net'],
        ),
      ];
      expect(detectTailscaleSuffixConflicts(accounts), isEmpty);
    });

    test('detects MagicDNS drift only for running accounts with suffixes', () {
      const accounts = [
        Tailscale(id: 'drifted', enable: true, suffixes: ['old.ts.net']),
        Tailscale(id: 'empty', enable: true),
        Tailscale(
          id: 'synced',
          enable: true,
          suffixes: ['ok.ts.net', 'corp.internal'],
        ),
        Tailscale(id: 'stopped', enable: true, suffixes: ['old.ts.net']),
      ];
      final statuses = {
        'drifted': const MeshStatus(
          state: MeshState.running,
          own: MeshPeer(id: '1', name: 'host', dnsName: 'host.new.ts.net.'),
        ),
        'empty': const MeshStatus(
          state: MeshState.running,
          own: MeshPeer(id: '2', name: 'host', dnsName: 'host.empty.ts.net.'),
        ),
        'synced': const MeshStatus(
          state: MeshState.running,
          own: MeshPeer(id: '3', name: 'host', dnsName: 'host.ok.ts.net.'),
        ),
        'stopped': const MeshStatus(
          state: MeshState.stopped,
          own: MeshPeer(id: '4', name: 'host', dnsName: 'host.stop.ts.net.'),
        ),
      };
      expect(detectMagicDnsDrifts(accounts, statuses), [
        const TailscaleSuffixDrift(
          accountId: 'drifted',
          expectedSuffix: 'new.ts.net',
          configuredSuffixes: ['old.ts.net'],
        ),
      ]);
    });

    test('detects port conflicts across Clash ports, proxies, and tunnels', () {
      const clash = PatchClashConfig(mixedPort: 7890, socksPort: 7891);
      const accounts = [
        Tailscale(
          id: 'home',
          label: 'Home',
          enable: true,
          localProxyPort: 7890,
          tunnels: [
            TailscaleTunnel(
              id: 't1',
              name: 'NAS',
              localPort: 10808,
              targetHost: '100.64.0.2',
              targetPort: 443,
            ),
            TailscaleTunnel(
              id: 't2',
              name: 'Off',
              localPort: 7891,
              targetHost: '100.64.0.3',
              targetPort: 22,
              enable: false,
            ),
          ],
        ),
        Tailscale(
          id: 'work',
          label: 'Work',
          enable: true,
          localProxyPort: 10808,
        ),
      ];
      final conflicts = detectTailscalePortConflicts(accounts, clash);
      expect(conflicts.map((c) => c.port).toList(), [7890, 10808]);
      expect(conflicts[0].owners.map((o) => o.kind).toList(), [
        TailscalePortOwnerKind.clashMixed,
        TailscalePortOwnerKind.accountProxy,
      ]);
      expect(conflicts[1].owners.map((o) => o.kind).toList(), [
        TailscalePortOwnerKind.tunnel,
        TailscalePortOwnerKind.accountProxy,
      ]);
    });
  });

  group('resolveTailscaleRoute', () {
    const home = Tailscale(
      id: 'home',
      label: 'Home',
      enable: true,
      suffixes: ['home.ts.net'],
      localProxyPort: 10801,
      tunnels: [
        TailscaleTunnel(
          id: 'ssh-nas',
          name: 'NAS SSH',
          localPort: 2222,
          targetHost: '100.64.0.10',
          targetPort: 22,
        ),
      ],
    );
    const work = Tailscale(
      id: 'work',
      label: 'Work',
      enable: true,
      suffixes: ['corp.internal'],
      localProxyPort: 10802,
    );
    final statuses = {
      'home': const MeshStatus(
        state: MeshState.running,
        own: MeshPeer(
          id: 'self-h',
          name: 'laptop',
          dnsName: 'laptop.home.ts.net.',
          addrs: ['100.64.0.1'],
        ),
        peers: [
          MeshPeer(
            id: 'nas',
            name: 'nas',
            dnsName: 'nas.home.ts.net.',
            addrs: ['100.64.0.10', 'fd7a:115c:a1e0::10'],
            online: true,
          ),
        ],
      ),
      'work': const MeshStatus(
        state: MeshState.running,
        own: MeshPeer(
          id: 'self-w',
          name: 'mac',
          dnsName: 'mac.work.ts.net.',
          addrs: ['100.64.1.1'],
        ),
      ),
    };

    test('matches peer IP, FQDN, shortname, suffix, and MagicDNS', () {
      final byIp = resolveTailscaleRoute(
        input: 'http://100.64.0.10:22/status',
        accounts: const [home, work],
        statuses: statuses,
      );
      expect(byIp.kind, TailscaleRouteMatchKind.peerIp);
      expect(byIp.account?.id, 'home');
      expect(byIp.peer?.id, 'nas');
      expect(byIp.effectiveLocalProxyPort, 10801);
      expect(byIp.matchingTunnels.map((t) => t.id), ['ssh-nas']);

      final byIpv6 = resolveTailscaleRoute(
        input: '[fd7a:115c:a1e0::10]:8443',
        accounts: const [home, work],
        statuses: statuses,
      );
      expect(byIpv6.kind, TailscaleRouteMatchKind.peerIp);
      expect(byIpv6.port, 8443);

      final byFqdn = resolveTailscaleRoute(
        input: 'NAS.HOME.TS.NET.',
        accounts: const [home, work],
        statuses: statuses,
      );
      expect(byFqdn.kind, TailscaleRouteMatchKind.peerFqdn);
      expect(byFqdn.peer?.id, 'nas');

      final byShort = resolveTailscaleRoute(
        input: 'nas',
        accounts: const [home, work],
        statuses: statuses,
      );
      expect(byShort.kind, TailscaleRouteMatchKind.peerShortname);
      expect(byShort.account?.id, 'home');

      final bySuffix = resolveTailscaleRoute(
        input: 'https://git.corp.internal/org/repo',
        accounts: const [home, work],
        statuses: statuses,
      );
      expect(bySuffix.kind, TailscaleRouteMatchKind.configuredSuffix);
      expect(bySuffix.account?.id, 'work');
      expect(
        bySuffix.matchedRule,
        'DOMAIN-SUFFIX,corp.internal,TAILSCALE-WORK',
      );

      final byMagic = resolveTailscaleRoute(
        input: 'db.work.ts.net',
        accounts: const [home, work],
        statuses: statuses,
      );
      expect(byMagic.kind, TailscaleRouteMatchKind.magicDnsSuffix);
      expect(byMagic.account?.id, 'work');
    });

    test('reports ambiguousConflict and unmatched accurately', () {
      const clash = [
        Tailscale(id: 'a', enable: true, suffixes: ['ts.net']),
        Tailscale(id: 'b', enable: true, suffixes: ['acme.ts.net']),
      ];
      final ambiguous = resolveTailscaleRoute(
        input: 'api.acme.ts.net',
        accounts: clash,
        statuses: const {},
      );
      expect(ambiguous.kind, TailscaleRouteMatchKind.ambiguousConflict);
      expect(ambiguous.conflictingAccountIds, ['a', 'b']);

      final unmatched = resolveTailscaleRoute(
        input: 'example.com',
        accounts: const [home, work],
        statuses: statuses,
      );
      expect(unmatched.kind, TailscaleRouteMatchKind.unmatched);
      expect(unmatched.account, isNull);
    });
  });
}
