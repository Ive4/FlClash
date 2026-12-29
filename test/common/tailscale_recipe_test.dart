import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

PatchEntry? _findEntry(
  List<PatchEntry> entries,
  PatchOp op,
  List<String> path,
) {
  for (final entry in entries) {
    if (entry.op == op &&
        entry.path.length == path.length &&
        [
          for (var i = 0; i < path.length; i++) entry.path[i] == path[i],
        ].every((match) => match)) {
      return entry;
    }
  }
  return null;
}

void main() {
  test(
    'emits suffix rules after user rules and DNS policy after overrides',
    () {
      final entries = recipePatchOf(
        const PatchInputs(
          patchConfig: PatchClashConfig(mixedPort: 7890),
          appendSystemDns: false,
          defaultUA: 'FlClash-Test',
          os: 'macos',
          addedRules: [
            Rule(
              ruleAction: RuleAction.DOMAIN,
              content: 'override.acme.ts.net',
              ruleTarget: 'DIRECT',
            ),
          ],
          tailscales: [
            Tailscale(
              id: 'work',
              enable: true,
              outbound: 'TAILSCALE-WORK',
              suffixes: ['+.Acme.TS.Net.', 'shared.internal'],
              interfaceName: 'en0',
              routingMark: 42,
            ),
            Tailscale(
              id: 'home',
              enable: true,
              outbound: 'home net',
              suffixes: ['home.ts.net', 'shared.internal'],
            ),
          ],
        ),
      );

      final ruleEntry = _findEntry(entries, PatchOp.prepend, const ['rules']);
      expect(ruleEntry?.value, [
        'DOMAIN,override.acme.ts.net,DIRECT',
        'DOMAIN-SUFFIX,acme.ts.net,TAILSCALE-WORK',
        'DOMAIN-SUFFIX,home.ts.net,home net',
      ]);

      final dnsEntry = _findEntry(entries, PatchOp.merge, const [
        'dns',
        'nameserver-policy',
      ]);
      expect(dnsEntry?.value, {'+.acme.ts.net': 'ts://TAILSCALE-WORK'});

      final meshEntry = _findEntry(entries, PatchOp.replace, const ['mesh']);
      final tailnets =
          (meshEntry?.value as Map<String, Object?>)['tailnets'] as List;
      final workMesh = tailnets[0] as Map<String, Object?>;
      expect(workMesh['interface-name'], 'en0');
      expect(workMesh.containsKey('routing-mark'), isFalse);
    },
  );

  test('gates interface-name to desktop and routing-mark to Linux', () {
    const account = Tailscale(
      id: 'default',
      enable: true,
      interfaceName: 'wlan0',
      routingMark: 255,
    );

    Map<String, Object?> meshFor(String os) {
      final entries = recipePatchOf(
        PatchInputs(
          patchConfig: const PatchClashConfig(),
          appendSystemDns: false,
          defaultUA: 'FlClash-Test',
          os: os,
          tailscales: const [account],
        ),
      );
      final mesh =
          _findEntry(entries, PatchOp.replace, const ['mesh'])!.value
              as Map<String, Object?>;
      return mesh['tailscale'] as Map<String, Object?>;
    }

    final linux = meshFor('linux');
    expect(linux['interface-name'], 'wlan0');
    expect(linux['routing-mark'], 255);

    final windows = meshFor('windows');
    expect(windows['interface-name'], 'wlan0');
    expect(windows.containsKey('routing-mark'), isFalse);

    final android = meshFor('android');
    expect(android.containsKey('interface-name'), isFalse);
    expect(android.containsKey('routing-mark'), isFalse);

    final ios = meshFor('ios');
    expect(ios.containsKey('interface-name'), isFalse);
    expect(ios.containsKey('routing-mark'), isFalse);

    final ohos = meshFor('ohos');
    expect(ohos.containsKey('interface-name'), isFalse);
    expect(ohos.containsKey('routing-mark'), isFalse);
  });

  test(
    'appends loopback listeners and map-form tunnels, skipping conflicts',
    () {
      final entries = recipePatchOf(
        const PatchInputs(
          patchConfig: PatchClashConfig(mixedPort: 7890),
          appendSystemDns: false,
          defaultUA: 'FlClash-Test',
          os: 'linux',
          tailscales: [
            Tailscale(
              id: 'home',
              enable: true,
              localProxyPort: 10801,
              tunnels: [
                TailscaleTunnel(
                  id: 't-ok',
                  name: 'NAS',
                  network: TailscaleTunnelNetwork.tcpUdp,
                  localPort: 15432,
                  targetHost: 'fd7a:115c:a1e0::1',
                  targetPort: 5432,
                ),
                TailscaleTunnel(
                  id: 't-clash',
                  localPort: 7890,
                  targetHost: '100.64.0.2',
                  targetPort: 80,
                ),
                TailscaleTunnel(
                  id: 't-off',
                  localPort: 15433,
                  targetHost: '100.64.0.2',
                  targetPort: 80,
                  enable: false,
                ),
              ],
            ),
            Tailscale(
              id: 'work',
              enable: true,
              localProxyPort: 10802,
              tunnels: [
                TailscaleTunnel(
                  id: 't-dup-a',
                  localPort: 19999,
                  targetHost: '100.64.1.2',
                  targetPort: 22,
                ),
              ],
            ),
            Tailscale(id: 'lab', enable: true, localProxyPort: 19999),
          ],
        ),
      );

      final listeners = _findEntry(entries, PatchOp.append, const [
        'listeners',
      ]);
      expect(listeners?.value, [
        {
          'name': 'tailscale-proxy-home',
          'type': 'mixed',
          'listen': '127.0.0.1',
          'port': 10801,
          'proxy': 'TAILSCALE-HOME',
        },
        {
          'name': 'tailscale-proxy-work',
          'type': 'mixed',
          'listen': '127.0.0.1',
          'port': 10802,
          'proxy': 'TAILSCALE-WORK',
        },
      ]);

      final tunnels = _findEntry(entries, PatchOp.append, const ['tunnels']);
      expect(tunnels?.value, [
        {
          'network': ['tcp', 'udp'],
          'address': '127.0.0.1:15432',
          'target': '[fd7a:115c:a1e0::1]:5432',
          'proxy': 'TAILSCALE-HOME',
        },
      ]);
    },
  );

  test('omits overlapping parent and child suffixes from rules and DNS', () {
    final entries = recipePatchOf(
      const PatchInputs(
        patchConfig: PatchClashConfig(),
        appendSystemDns: false,
        defaultUA: 'FlClash-Test',
        os: 'macos',
        tailscales: [
          Tailscale(id: 'a', enable: true, suffixes: ['ts.net']),
          Tailscale(id: 'b', enable: true, suffixes: ['acme.ts.net']),
        ],
      ),
    );

    expect(_findEntry(entries, PatchOp.prepend, const ['rules']), isNull);
    expect(
      _findEntry(entries, PatchOp.merge, const ['dns', 'nameserver-policy']),
      isNull,
    );
  });
}
