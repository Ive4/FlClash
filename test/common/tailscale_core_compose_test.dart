import 'package:fl_clash/common/recipe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/core_compose.dart';

Future<Map<String, dynamic>> _compose({
  required Map<String, Object?> source,
  PatchClashConfig patchConfig = const PatchClashConfig(),
  List<Rule> addedRules = const [],
  Tailscale tailscale = defaultTailscale,
  List<Tailscale> tailscales = const [],
  String os = 'macos',
  bool inbounds = true,
  bool system = true,
  bool hostEffects = true,
}) => composedByCore(
  source,
  recipePatchOf(
    PatchInputs(
      patchConfig: patchConfig,
      appendSystemDns: false,
      defaultUA: 'FlClash-Test',
      os: os,
      addedRules: addedRules,
      tailscale: tailscale,
      tailscales: tailscales,
    ),
  ),
  inbounds: inbounds,
  system: system,
  hostEffects: hostEffects,
);

const _multiTailnets = [
  Tailscale(
    id: 'work',
    label: 'Work',
    enable: true,
    outbound: 'TAILSCALE-WORK',
    suffixes: ['acme.ts.net'],
    localProxyPort: 10811,
    interfaceName: 'en0',
    tunnels: [
      TailscaleTunnel(
        id: 't-tcp',
        name: 'API',
        network: TailscaleTunnelNetwork.tcp,
        localPort: 18081,
        targetHost: '100.64.1.10',
        targetPort: 443,
      ),
      TailscaleTunnel(
        id: 't-udp',
        name: 'DNS',
        network: TailscaleTunnelNetwork.udp,
        localPort: 15353,
        targetHost: '100.64.1.53',
        targetPort: 53,
      ),
    ],
  ),
  Tailscale(
    id: 'home',
    label: 'Home',
    enable: true,
    outbound: 'TAILSCALE-HOME',
    suffixes: ['home.example'],
    localProxyPort: 10812,
    tunnels: [
      TailscaleTunnel(
        id: 't-both',
        name: 'NAS',
        network: TailscaleTunnelNetwork.tcpUdp,
        localPort: 15432,
        targetHost: 'fd7a:115c:a1e0::1',
        targetPort: 5432,
      ),
    ],
  ),
];

void main() {
  composedTest(
    'minimal profile composes multi-tailnet DNS, rules, listeners, tunnels',
    () async {
      final config = await _compose(
        source: const {},
        patchConfig: const PatchClashConfig(mixedPort: 7890),
        tailscales: _multiTailnets,
      );

      final mesh = config['mesh'] as Map<String, dynamic>;
      final tailnets = mesh['tailnets'] as List<dynamic>;
      expect(tailnets, hasLength(2));
      expect((tailnets[0] as Map)['id'], 'work');
      expect((tailnets[0] as Map)['interface-name'], 'en0');
      expect((tailnets[1] as Map)['id'], 'home');

      final dns = config['dns'] as Map<String, dynamic>;
      final policy = dns['nameserver-policy'] as Map<String, dynamic>;
      expect(policy['+.acme.ts.net'], 'ts://TAILSCALE-WORK');
      expect(policy['+.home.example'], 'ts://TAILSCALE-HOME');

      final rules = (config['rules'] as List<dynamic>).cast<String>();
      expect(rules, contains('DOMAIN-SUFFIX,acme.ts.net,TAILSCALE-WORK'));
      expect(rules, contains('DOMAIN-SUFFIX,home.example,TAILSCALE-HOME'));

      final listeners = (config['listeners'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(listeners, hasLength(2));
      expect(listeners[0]['name'], 'tailscale-proxy-work');
      expect(listeners[0]['port'], 10811);
      expect(listeners[1]['name'], 'tailscale-proxy-home');
      expect(listeners[1]['port'], 10812);

      final tunnels = (config['tunnels'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(tunnels, hasLength(3));
      expect(tunnels[0]['network'], ['tcp']);
      expect(tunnels[1]['network'], ['udp']);
      expect(tunnels[2]['network'], ['tcp', 'udp']);
      expect(tunnels[2]['target'], '[fd7a:115c:a1e0::1]:5432');
    },
  );

  composedTest(
    'explicit null dns, listeners, tunnels, and rules compose cleanly',
    () async {
      final config = await _compose(
        source: const {
          'dns': null,
          'listeners': null,
          'tunnels': null,
          'rules': null,
        },
        patchConfig: const PatchClashConfig(mixedPort: 7890),
        tailscales: _multiTailnets,
      );

      final dns = config['dns'] as Map<String, dynamic>;
      final policy = dns['nameserver-policy'] as Map<String, dynamic>;
      expect(policy['+.acme.ts.net'], 'ts://TAILSCALE-WORK');
      expect(policy['+.home.example'], 'ts://TAILSCALE-HOME');
      expect(config['listeners'], hasLength(2));
      expect(config['tunnels'], hasLength(3));
      expect(
        config['rules'],
        containsAll([
          'DOMAIN-SUFFIX,acme.ts.net,TAILSCALE-WORK',
          'DOMAIN-SUFFIX,home.example,TAILSCALE-HOME',
        ]),
      );
    },
  );

  composedTest(
    'preserves existing nameserver-policy, listeners, tunnels, and rules',
    () async {
      final config = await _compose(
        source: const {
          'dns': {
            'enable': true,
            'nameserver': ['1.1.1.1'],
            'nameserver-policy': {'+.corp.local': '10.0.0.2'},
          },
          'listeners': [
            {
              'name': 'existing-socks',
              'type': 'socks',
              'listen': '127.0.0.1',
              'port': 11080,
            },
          ],
          'tunnels': [
            {
              'network': ['tcp'],
              'address': '127.0.0.1:19000',
              'target': '1.2.3.4:443',
              'proxy': 'DIRECT',
            },
          ],
          'rules': ['DOMAIN,keep.example,DIRECT', 'MATCH,DIRECT'],
        },
        patchConfig: const PatchClashConfig(mixedPort: 7890),
        addedRules: const [
          Rule(
            ruleAction: RuleAction.DOMAIN,
            content: 'override.acme.ts.net',
            ruleTarget: 'DIRECT',
          ),
        ],
        tailscales: _multiTailnets,
      );

      final policy =
          (config['dns'] as Map<String, dynamic>)['nameserver-policy']
              as Map<String, dynamic>;
      expect(policy['+.corp.local'], '10.0.0.2');
      expect(policy['+.acme.ts.net'], 'ts://TAILSCALE-WORK');
      expect(policy['+.home.example'], 'ts://TAILSCALE-HOME');

      final listeners = (config['listeners'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(listeners.map((e) => e['name']), [
        'existing-socks',
        'tailscale-proxy-work',
        'tailscale-proxy-home',
      ]);

      final tunnels = (config['tunnels'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(tunnels.map((e) => e['address']), [
        '127.0.0.1:19000',
        '127.0.0.1:18081',
        '127.0.0.1:15353',
        '127.0.0.1:15432',
      ]);

      final rules = (config['rules'] as List<dynamic>).cast<String>();
      expect(rules, [
        'DOMAIN,override.acme.ts.net,DIRECT',
        'DOMAIN-SUFFIX,acme.ts.net,TAILSCALE-WORK',
        'DOMAIN-SUFFIX,home.example,TAILSCALE-HOME',
        'DOMAIN,keep.example,DIRECT',
        'MATCH,DIRECT',
      ]);
    },
  );

  composedTest(
    'omits conflicting suffixes and colliding ports and still validates',
    () async {
      final config = await _compose(
        source: const {},
        patchConfig: const PatchClashConfig(mixedPort: 7890),
        tailscales: const [
          Tailscale(
            id: 'a',
            enable: true,
            outbound: 'TAILSCALE-A',
            suffixes: ['ts.net', 'only-a.internal'],
            localProxyPort: 7890,
            tunnels: [
              TailscaleTunnel(
                id: 't-dup-a',
                localPort: 19999,
                targetHost: '100.64.0.2',
                targetPort: 80,
              ),
              TailscaleTunnel(
                id: 't-ok',
                localPort: 19998,
                targetHost: '100.64.0.3',
                targetPort: 80,
              ),
            ],
          ),
          Tailscale(
            id: 'b',
            enable: true,
            outbound: 'TAILSCALE-B',
            suffixes: ['acme.ts.net', 'only-b.internal'],
            localProxyPort: 19999,
          ),
        ],
      );

      final policy =
          (config['dns'] as Map<String, dynamic>)['nameserver-policy']
              as Map<String, dynamic>;
      expect(
        policy.keys,
        containsAll(['+.only-a.internal', '+.only-b.internal']),
      );
      expect(policy.containsKey('+.ts.net'), isFalse);
      expect(policy.containsKey('+.acme.ts.net'), isFalse);

      final rules = (config['rules'] as List<dynamic>).cast<String>();
      expect(rules, contains('DOMAIN-SUFFIX,only-a.internal,TAILSCALE-A'));
      expect(rules, contains('DOMAIN-SUFFIX,only-b.internal,TAILSCALE-B'));
      expect(rules.any((r) => r.contains('ts.net')), isFalse);

      expect(config['listeners'], isNull);
      final tunnels = (config['tunnels'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(tunnels.map((e) => e['address']), ['127.0.0.1:19998']);
    },
  );

  composedTest(
    'untrusted URL subscription with inbounds false keeps app Tailscale access',
    () async {
      final config = await _compose(
        source: const {
          'listeners': [
            {
              'name': 'untrusted',
              'type': 'mixed',
              'listen': '0.0.0.0',
              'port': 22222,
            },
          ],
        },
        patchConfig: const PatchClashConfig(mixedPort: 7890),
        tailscales: _multiTailnets,
        inbounds: false,
      );

      final listeners = (config['listeners'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(listeners.map((e) => e['name']), [
        'tailscale-proxy-work',
        'tailscale-proxy-home',
      ]);
      expect(config['tunnels'], hasLength(3));
    },
  );

  composedTest(
    'developer build with hostEffects false withholds listeners and tunnels',
    () async {
      final config = await _compose(
        source: const {},
        patchConfig: const PatchClashConfig(mixedPort: 7890),
        tailscales: _multiTailnets,
        hostEffects: false,
      );

      expect(config['listeners'], isEmpty);
      expect(config['tunnels'], isEmpty);
      expect(
        (config['mesh'] as Map<String, dynamic>)['tailnets'],
        hasLength(2),
      );
    },
  );

  composedTest(
    'source listener on same port as Tailscale localProxyPort',
    () async {
      final config = await _compose(
        source: const {
          'listeners': [
            {
              'name': 'existing-mixed',
              'type': 'mixed',
              'listen': '127.0.0.1',
              'port': 10811,
            },
          ],
        },
        patchConfig: const PatchClashConfig(mixedPort: 7890),
        tailscales: const [
          Tailscale(
            id: 'work',
            enable: true,
            outbound: 'TAILSCALE-WORK',
            localProxyPort: 10811,
          ),
        ],
      );

      final listeners = (config['listeners'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(listeners, isNotEmpty);
    },
  );

  composedTest(
    'single legacy default tailnet composes mesh.tailscale with access entries',
    () async {
      final config = await _compose(
        source: const {},
        patchConfig: const PatchClashConfig(mixedPort: 7890),
        tailscale: const Tailscale(
          enable: true,
          suffixes: ['legacy.ts.net'],
          localProxyPort: 10820,
          tunnels: [
            TailscaleTunnel(
              id: 't-legacy',
              name: 'Legacy SSH',
              localPort: 12222,
              targetHost: '100.64.0.9',
              targetPort: 22,
            ),
          ],
        ),
      );

      final mesh = config['mesh'] as Map<String, dynamic>;
      expect(mesh.containsKey('tailscale'), isTrue);
      expect(mesh.containsKey('tailnets'), isFalse);

      final policy =
          (config['dns'] as Map<String, dynamic>)['nameserver-policy']
              as Map<String, dynamic>;
      expect(policy['+.legacy.ts.net'], 'ts://TAILSCALE');

      final rules = (config['rules'] as List<dynamic>).cast<String>();
      expect(rules, contains('DOMAIN-SUFFIX,legacy.ts.net,TAILSCALE'));

      final listeners = (config['listeners'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(listeners, [
        {
          'name': 'tailscale-proxy-default',
          'type': 'mixed',
          'listen': '127.0.0.1',
          'port': 10820,
          'proxy': 'TAILSCALE',
        },
      ]);

      final tunnels = (config['tunnels'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(tunnels, [
        {
          'network': ['tcp'],
          'address': '127.0.0.1:12222',
          'target': '100.64.0.9:22',
          'proxy': 'TAILSCALE',
        },
      ]);
    },
  );
}
