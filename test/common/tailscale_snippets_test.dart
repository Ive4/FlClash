import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/features/tailscale/tailscale.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const home = Tailscale(
    id: 'home',
    label: 'Home',
    enable: true,
    suffixes: ['home.ts.net', 'shared.internal'],
    localProxyPort: 10801,
  );
  const work = Tailscale(
    id: 'work',
    label: 'Work',
    enable: true,
    suffixes: ['corp.internal', 'shared.internal'],
  );
  const peer = MeshPeer(
    id: 'nas',
    name: 'nas',
    dnsName: 'nas.home.ts.net.',
    addrs: ['100.64.0.10'],
    online: true,
  );
  const status = MeshStatus(
    state: MeshState.running,
    own: MeshPeer(
      id: 'self',
      name: 'mac',
      dnsName: 'mac.home.ts.net.',
      addrs: ['100.64.0.1'],
    ),
    peers: [peer],
  );

  test(
    'PAC script uses per-account ports, fallback port, and skips conflicts',
    () {
      final pac = generateTailscalePacScript(
        accounts: const [home, work],
        fallbackMixedPort: 7890,
      );
      expect(pac, contains('function FindProxyForURL(url, host)'));
      expect(pac, contains('dnsDomainIs(h, ".home.ts.net")'));
      expect(
        pac,
        contains('PROXY 127.0.0.1:10801; SOCKS5 127.0.0.1:10801; DIRECT'),
      );
      expect(pac, contains('dnsDomainIs(h, ".corp.internal")'));
      expect(
        pac,
        contains('PROXY 127.0.0.1:7890; SOCKS5 127.0.0.1:7890; DIRECT'),
      );
      expect(pac, isNot(contains('shared.internal')));
    },
  );

  test('SSH config generates suffix wildcards and peer aliases', () {
    final config = generateTailscaleSshConfig(
      accounts: const [home, work],
      statuses: const {'home': status},
      fallbackMixedPort: 7890,
    );
    expect(config, contains('Host *.home.ts.net'));
    expect(config, contains('Host *.corp.internal'));
    expect(config, isNot(contains('shared.internal')));
    expect(config, contains('Host nas'));
    expect(config, contains('HostName nas.home.ts.net'));
    expect(config, contains('ProxyCommand nc -X 5 -x 127.0.0.1:10801 %h %p'));
  });

  test('peer SSH command uses DNS name, effective port, and optional user', () {
    expect(
      generatePeerSshCommand(
        account: home,
        peer: peer,
        status: status,
        fallbackMixedPort: 7890,
      ),
      "ssh -o ProxyCommand='nc -X 5 -x 127.0.0.1:10801 %h %p' nas.home.ts.net",
    );
    expect(
      generatePeerSshCommand(
        account: work,
        peer: const MeshPeer(id: 'box', name: 'box', addrs: ['100.64.2.5']),
        status: const MeshStatus(state: MeshState.running),
        fallbackMixedPort: 7890,
        user: 'admin',
      ),
      "ssh -o ProxyCommand='nc -X 5 -x 127.0.0.1:7890 %h %p' admin@100.64.2.5",
    );
  });

  test('shell env exports HTTP, HTTPS, and socks5h ALL_PROXY', () {
    final env = generateTailscaleShellEnv(
      account: home,
      fallbackMixedPort: 7890,
    );
    expect(env, contains('export HTTP_PROXY="http://127.0.0.1:10801"'));
    expect(env, contains('export HTTPS_PROXY="http://127.0.0.1:10801"'));
    expect(env, contains('export ALL_PROXY="socks5h://127.0.0.1:10801"'));
    expect(env, contains('export all_proxy="\$ALL_PROXY"'));
  });

  test('falls back to defaultMixedPort when fallbackMixedPort is invalid', () {
    final env = generateTailscaleShellEnv(account: work, fallbackMixedPort: 0);
    expect(env, contains('127.0.0.1:$defaultMixedPort'));
    final pac = generateTailscalePacScript(
      accounts: const [work],
      fallbackMixedPort: -1,
    );
    expect(pac, contains('127.0.0.1:$defaultMixedPort'));
  });
}
