import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/common/tailscale/tailscale_shim_installer.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/features/tailscale/tailscale.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

bool _isCgnatIpv4(String ip) {
  final o = ip.split('.').map(int.tryParse).toList();
  return o.length == 4 &&
      o.every((v) => v != null && v >= 0 && v <= 255) &&
      o[0] == 100 &&
      o[1]! >= 64 &&
      o[1]! <= 127;
}

const _home = Tailscale(
  id: defaultTailscaleAccountId,
  label: 'Home',
  enable: true,
);
const _work = Tailscale(id: 'work', label: 'Work', enable: true);
const _off = Tailscale(id: 'off', label: 'Off', enable: false);

const _homeStatus = MeshStatus(
  id: defaultTailscaleAccountId,
  state: MeshState.running,
  name: 'home.ts.net',
  exitNode: 'peer-exit',
  own: MeshPeer(
    id: 'self-home',
    name: 'mac-home',
    dnsName: 'mac-home.home.ts.net',
    addrs: ['100.64.0.1/32', 'fd7a:115c:a1e0::1/128'],
    os: 'macos',
    online: true,
  ),
  peers: [
    MeshPeer(
      id: 'peer-exit',
      name: 'nas-home',
      dnsName: 'nas-home.home.ts.net.',
      addrs: ['100.64.0.2/32', 'fd7a:115c:a1e0::2/128'],
      os: 'linux',
      online: true,
      exitOption: true,
    ),
    MeshPeer(
      id: 'shared-id',
      name: 'tablet',
      dnsName: 'tablet.home.ts.net',
      addrs: ['100.64.0.3/32'],
      os: 'iOS',
      exitOption: true,
    ),
  ],
);

const _workStatus = MeshStatus(
  id: 'work',
  state: MeshState.running,
  name: 'acme.ts.net',
  own: MeshPeer(
    id: 'self-work',
    name: 'mac-work',
    dnsName: 'mac-work.acme.ts.net.',
    addrs: ['100.100.1.1/32'],
    os: 'macos',
    online: true,
  ),
  peers: [
    MeshPeer(
      id: 'shared-id',
      name: 'build-box',
      dnsName: 'build-box.acme.ts.net',
      addrs: ['100.100.1.2/32'],
      os: 'linux',
      online: true,
    ),
    MeshPeer(
      id: 'peer-v6',
      name: 'v6-only',
      dnsName: 'v6-only.acme.ts.net',
      addrs: ['fd7a:115c:a1e0:b1::99/128'],
      os: 'linux',
      online: true,
    ),
  ],
);

const _multi = TailscaleCliSnapshot(
  accounts: [_home, _work, _off],
  statuses: {
    defaultTailscaleAccountId: _homeStatus,
    'work': _workStatus,
    'off': MeshStatus(state: MeshState.running, name: 'off.ts.net'),
  },
  tunEnabled: true,
);

const _stopped = TailscaleCliSnapshot(
  accounts: [_home],
  statuses: {defaultTailscaleAccountId: MeshStatus(state: MeshState.stopped)},
  tunEnabled: false,
);

Future<ProcessResult> _ok(String e, List<String> a) async =>
    ProcessResult(0, 0, '', '');

Map<String, dynamic> _map(Object? v) =>
    (v is String ? jsonDecode(v) : v) as Map<String, dynamic>;

Future<TailscaleCliResult> _eval(
  List<String> args, {
  TailscaleCliSnapshot s = _multi,
  String? account,
  TailscaleCliPing? ping,
}) => evaluateTailscaleCli(
  args,
  snapshot: s,
  requestedAccount: account,
  pingPeer: ping,
);

Future<Directory> _tmp(String prefix) async {
  final dir = await Directory.systemTemp.createTemp(prefix);
  addTearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });
  return dir;
}

File _put(String path, String text) => File(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(text);

Future<ProcessResult> _sh(
  String shim,
  List<String> args,
  Map<String, String> env,
) => Process.run('/bin/sh', [shim, ...args], environment: env);

final _msgErr = throwsA(isA<MessageException>());
const _marker = '# $tailscaleShimMarker\n';

void main() {
  test('status --json matches PrismKit schema and merges peers', () async {
    final res = await _eval(['status', '--json']);
    expect(res.exitCode, 0);
    final j = _map(res.stdout);
    expect(j['Version'], tailscaleShimVersion);
    expect(j['TUN'], isTrue);
    expect(j['BackendState'], 'Running');
    expect(j['MagicDNSSuffix'], 'home.ts.net');
    expect(j['TailscaleIPs'], ['100.64.0.1', 'fd7a:115c:a1e0::1']);
    expect(_map(j['CurrentTailnet'])['Name'], 'home.ts.net');
    expect(_map(j['CurrentTailnet'])['MagicDNSSuffix'], 'home.ts.net');
    expect(_map(j['CurrentTailnet'])['MagicDNSEnabled'], isTrue);
    final self = _map(j['Self']);
    expect(self['HostName'], 'mac-home');
    expect(self['DNSName'], 'mac-home.home.ts.net.');
    expect(self['TailscaleIPs'], ['100.64.0.1', 'fd7a:115c:a1e0::1']);
    expect(self['OS'], 'macos');
    expect(self['Online'], isTrue);
    final peers = _map(j['Peer']);
    expect(
      peers.keys,
      containsAll(['peer-exit', 'shared-id', 'work:shared-id', 'peer-v6']),
    );
    final nas = _map(peers['peer-exit']);
    expect(nas['HostName'], 'nas-home');
    expect(nas['DNSName'], 'nas-home.home.ts.net.');
    expect(nas['TailscaleIPs'], ['100.64.0.2', 'fd7a:115c:a1e0::2']);
    expect(nas['OS'], 'linux');
    expect(nas['Online'], isTrue);
    expect(nas['ExitNode'], isTrue);
    expect(_map(peers['work:shared-id'])['DNSName'], 'build-box.acme.ts.net.');
  });

  test(
    'status handles scoping, --active, --peers=false, --self=false, stopped',
    () async {
      final envJ = _map(
        (await _eval(['status', '--json'], account: 'work')).stdout,
      );
      expect(_map(envJ['CurrentTailnet'])['Name'], 'acme.ts.net');
      expect(_map(envJ['Peer']).keys, ['shared-id', 'peer-v6']);
      final ovr = _map(
        (await _eval([
          'status',
          '--json',
          '--account=Home',
          '--peers=false',
          '--self=false',
        ], account: 'work')).stdout,
      );
      expect(_map(ovr['CurrentTailnet'])['Name'], 'home.ts.net');
      expect(ovr['Peer'], isEmpty);
      expect(ovr['Self'], isNull);
      final act = _map(
        _map((await _eval(['status', '--json', '--active'])).stdout)['Peer'],
      );
      expect(_map(act['shared-id'])['HostName'], 'build-box');
      expect(act.containsKey('work:shared-id'), isFalse);
      expect(act.containsKey('peer-exit'), isTrue);
      expect(
        (await _eval(['status', '--json'], account: 'unknown')).exitCode,
        1,
      );
      final stopJ = await _eval(['status', '--json'], s: _stopped);
      expect(stopJ.exitCode, 0);
      expect(_map(stopJ.stdout)['BackendState'], 'Stopped');
      final plain = await _eval(['status']);
      expect(plain.exitCode, 0);
      expect(plain.stdout, contains('active; exit node'));
      expect(plain.stdout, contains('offline'));
      expect((await _eval(['status'], s: _stopped)).exitCode, 1);
    },
  );

  test('ip handles -4, -6, -1, peer lookup, and stopped state', () async {
    final v4 = (await _eval(['ip', '-4'])).stdout.trim();
    expect(v4, '100.64.0.1');
    expect(_isCgnatIpv4(v4), isTrue);
    expect((await _eval(['ip', '-6'])).stdout.trim(), 'fd7a:115c:a1e0::1');
    expect((await _eval(['ip', '-1'])).stdout.trim(), '100.64.0.1');
    expect(
      (await _eval(['ip', '-4', 'build-box.acme.ts.net.'])).stdout.trim(),
      '100.100.1.2',
    );
    expect((await _eval(['ip', '-4', 'v6-only'])).exitCode, 1);
    expect((await _eval(['ip', 'missing'])).exitCode, 1);
    expect((await _eval(['ip', '-4'], s: _stopped)).exitCode, 1);
  });

  test('version, whois, ping, exit-node list, and mutating refusals', () async {
    expect(
      (await _eval(['version'], s: _stopped)).stdout,
      contains(tailscaleShimVersion),
    );
    final vj = _map((await _eval(['version', '--json'], s: _stopped)).stdout);
    expect(vj['majorMinorPatch'], tailscaleShimVersion);
    expect(vj['gitCommit'], 'flclash-shim');
    expect(
      (await _eval(['-V'], s: _stopped)).stdout,
      contains(tailscaleShimVersion),
    );

    final wj = _map(
      (await _eval(['whois', '--json', '100.64.0.2:41641'])).stdout,
    );
    expect(_map(wj['Node'])['ID'], 'peer-exit');
    expect(_map(wj['Node'])['Name'], 'nas-home.home.ts.net.');
    expect(_map(_map(wj['Node'])['Hostinfo'])['Hostname'], 'nas-home');
    expect(
      (await _eval(['whois', '[fd7a:115c:a1e0::2]:8080'])).stdout,
      contains('100.64.0.2'),
    );
    expect((await _eval(['whois', '100.64.99.99'])).exitCode, 1);

    final pings = <(String, String, Duration)>[];
    final pr = await _eval(
      ['ping', '-c', '2', '--timeout', '250ms', 'nas-home'],
      ping: (id, ip, {required timeout}) async {
        pings.add((id, ip, timeout));
        return const MeshPingResult(
          latency: Duration(milliseconds: 14),
          path: MeshPath.direct,
        );
      },
    );
    expect(pr.exitCode, 0);
    expect(pings, hasLength(2));
    expect(pings.first, (
      defaultTailscaleAccountId,
      '100.64.0.2',
      const Duration(milliseconds: 250),
    ));
    expect((await _eval(['ping', 'nas-home'])).exitCode, 1);

    final ex = await _eval(['exit-node', 'list']);
    expect(ex.exitCode, 0);
    expect(ex.stdout, contains('selected'));
    expect(ex.stdout, contains('offline'));
    expect(ex.stdout, isNot(contains('build-box')));
    expect((await _eval(['exit-node', 'bad'])).exitCode, 1);

    for (final cmd in ['up', 'logout']) {
      final ref = await _eval([cmd]);
      expect(ref.exitCode, 1);
      expect(ref.stderr, contains('managed in FlClash'));
    }
  });

  test('live loopback server + POSIX shim script + offline fallback', () async {
    final dir = await _tmp('flclash-ts-live-');
    final server = await TailscaleCliServer.start(
      endpointDir: p.join(dir.path, 'ep'),
      onCommand: (args, {requestedAccount}) =>
          _eval(args, account: requestedAccount),
    );
    final shim = _put(
      p.join(dir.path, 'tailscale'),
      buildPosixTailscaleShimScript(
        endpointPaths: [p.join(dir.path, 'absent')],
      ),
    );
    expect((await Process.run('/bin/chmod', ['0755', shim.path])).exitCode, 0);
    final env = {'FLCLASH_SHIM_ENDPOINT': server.endpointPath};
    try {
      final st = await _sh(shim.path, ['status', '--json'], env);
      expect(st.exitCode, 0, reason: '${st.stderr}');
      final j = _map(st.stdout);
      expect(j['BackendState'], 'Running');
      expect(
        _map(_map(j['Peer'])['peer-exit'])['DNSName'],
        'nas-home.home.ts.net.',
      );
      final sc = await _sh(
        shim.path,
        ['status', '--json'],
        {...env, 'FLCLASH_TAILNET': 'work'},
      );
      expect(_map(_map(sc.stdout)['CurrentTailnet'])['Name'], 'acme.ts.net');
      final ip = await _sh(shim.path, ['ip', '-4'], env);
      expect(ip.exitCode, 0, reason: '${ip.stderr}');
      expect(_isCgnatIpv4('${ip.stdout}'.trim()), isTrue);
    } finally {
      await server.close();
    }
    final offSt = await _sh(shim.path, ['status', '--json'], env);
    expect(offSt.exitCode, 0);
    expect(_map(offSt.stdout)['BackendState'], 'Stopped');
    expect((await _sh(shim.path, ['ip', '-4'], env)).exitCode, 1);
  }, skip: Platform.isWindows);

  test(
    'MacOSTailscaleShimInstaller lifecycle, osascript, conflict, shadowing',
    () async {
      final dir = await _tmp('flclash-ts-mac-');
      final target = p.join(dir.path, 'bin', 'tailscale');
      await Directory(p.dirname(target)).create(recursive: true);
      final mac = MacOSTailscaleShimInstaller(
        cliCandidates: [target],
        officialAppExecutable: p.join(dir.path, 'absent'),
        run: _ok,
      );
      expect(
        (await mac.install(appSupportDir: dir.path)).status,
        TailscaleShimStatus.installed,
      );
      expect(File(target).readAsStringSync(), contains(tailscaleShimMarker));
      expect(
        (await mac.uninstall(appSupportDir: dir.path)).status,
        TailscaleShimStatus.notInstalled,
      );

      final esc = <String>[];
      final macEsc = MacOSTailscaleShimInstaller(
        cliCandidates: [p.join(dir.path, 'missing', 'tailscale')],
        officialAppExecutable: p.join(dir.path, 'absent'),
        run: (e, a) async {
          esc.add('$e ${a.join(' ')}');
          return ProcessResult(0, 0, '', '');
        },
      );
      await macEsc.install(appSupportDir: dir.path);
      expect(esc.single, contains('/usr/bin/osascript'));
      expect(esc.single, contains('/usr/bin/install -m 0755'));

      if (!Platform.isWindows) {
        final roDir = p.join(dir.path, 'ro');
        final roFile = _put(p.join(roDir, 'tailscale'), _marker);
        await Process.run('/bin/chmod', ['0555', roDir]);
        addTearDown(() => Process.run('/bin/chmod', ['0755', roDir]));
        final rm = MacOSTailscaleShimInstaller(
          cliCandidates: [roFile.path],
          officialAppExecutable: p.join(dir.path, 'absent'),
          run: (e, a) async => ProcessResult(0, 1, '', 'canceled'),
        );
        await expectLater(() => rm.uninstall(appSupportDir: dir.path), _msgErr);
      }

      final off = _put(p.join(dir.path, 'Tailscale'), 'official');
      final shim = _put(p.join(dir.path, 'shim'), _marker);
      final shadowed = MacOSTailscaleShimInstaller(
        cliCandidates: [shim.path],
        officialAppExecutable: off.path,
        run: _ok,
      );
      final sc = await shadowed.check();
      expect(sc.status, TailscaleShimStatus.shadowedByOfficial);
      expect(sc.conflictingPath, off.path);
      await expectLater(
        () => shadowed.install(appSupportDir: dir.path),
        _msgErr,
      );

      final custom = _put(p.join(dir.path, 'custom'), 'custom');
      final unmanaged = MacOSTailscaleShimInstaller(
        cliCandidates: [custom.path],
        officialAppExecutable: p.join(dir.path, 'absent'),
        run: _ok,
      );
      await expectLater(
        () => unmanaged.install(appSupportDir: dir.path),
        _msgErr,
      );
      await unmanaged.uninstall(appSupportDir: dir.path);
      expect(custom.existsSync(), isTrue);
    },
  );

  test(
    'LinuxTailscaleShimInstaller lifecycle, fallback, elevate, shadowing',
    () async {
      final dir = await _tmp('flclash-ts-linux-');
      final primary = p.join(dir.path, 'usr-local', 'tailscale');
      await Directory(p.dirname(primary)).create(recursive: true);
      final direct = LinuxTailscaleShimInstaller(
        home: dir.path,
        searchPath: '',
        cliCandidates: [primary],
        run: _ok,
        elevate: (_) async => false,
      );
      expect(
        (await direct.install(appSupportDir: dir.path)).status,
        TailscaleShimStatus.installed,
      );
      expect(
        (await direct.uninstall(appSupportDir: dir.path)).status,
        TailscaleShimStatus.notInstalled,
      );

      final localBin = p.join(dir.path, '.local', 'bin');
      final fb = LinuxTailscaleShimInstaller(
        home: dir.path,
        searchPath: '/usr/bin:$localBin',
        cliCandidates: [
          p.join(dir.path, 'missing', 'tailscale'),
          p.join(localBin, 'tailscale'),
        ],
        run: _ok,
        elevate: (_) async => false,
      );
      expect((await fb.install(appSupportDir: dir.path)).installedPaths, [
        p.join(localBin, 'tailscale'),
      ]);

      final elevated = <List<String>>[];
      final esc = LinuxTailscaleShimInstaller(
        home: dir.path,
        searchPath: '/usr/bin',
        cliCandidates: [p.join(dir.path, 'missing', 'tailscale')],
        run: _ok,
        elevate: (cmd) async {
          elevated.add(cmd);
          return false;
        },
      );
      await expectLater(() => esc.install(appSupportDir: dir.path), _msgErr);
      expect(elevated.single.first, 'install');

      final off = _put(p.join(dir.path, 'official'), 'official');
      final shim = _put(p.join(dir.path, 'shim'), _marker);
      final sh = LinuxTailscaleShimInstaller(
        home: dir.path,
        searchPath: '/usr/bin',
        cliCandidates: [off.path, shim.path],
        run: _ok,
        elevate: (_) async => true,
      );
      expect((await sh.check()).status, TailscaleShimStatus.shadowedByOfficial);
      await expectLater(() => sh.install(appSupportDir: dir.path), _msgErr);
    },
  );

  test(
    'WindowsTailscaleShimInstaller lifecycle, shadowing, and conflict',
    () async {
      final dir = await _tmp('flclash-ts-win-');
      final pf = p.join(dir.path, 'ProgramFiles');
      final app = p.join(dir.path, 'AppData');
      final ps = <List<String>>[];
      final win = WindowsTailscaleShimInstaller(
        programFiles: pf,
        appSupportDir: app,
        run: (e, a) async {
          expect(e, 'powershell.exe');
          ps.add(a);
          return ProcessResult(0, 0, '', '');
        },
      );
      final target = p.join(app, 'bin', 'tailscale.cmd');
      final inst = await win.install(appSupportDir: app);
      expect(inst.status, TailscaleShimStatus.installed);
      expect(inst.installedPaths, [target]);
      expect(File(target).readAsStringSync(), contains(tailscaleShimMarker));

      final off = _put(p.join(pf, 'Tailscale', 'tailscale.exe'), 'official');
      final chk = await win.check();
      expect(chk.status, TailscaleShimStatus.shadowedByOfficial);
      expect(chk.conflictingPath, off.path);
      await expectLater(() => win.install(appSupportDir: app), _msgErr);
      expect(
        (await win.uninstall(appSupportDir: app)).status,
        TailscaleShimStatus.notInstalled,
      );
      expect(File(target).existsSync(), isFalse);
      expect(ps, hasLength(2));

      final conflictDir = p.join(dir.path, 'Conflict');
      final conflict = _put(
        p.join(conflictDir, 'bin', 'tailscale.cmd'),
        '@echo off\n',
      );
      final ci = WindowsTailscaleShimInstaller(
        programFiles: p.join(dir.path, 'EmptyPF'),
        appSupportDir: conflictDir,
        run: _ok,
      );
      await expectLater(() => ci.install(appSupportDir: conflictDir), _msgErr);
      expect(conflict.existsSync(), isTrue);
    },
  );
}
