import 'package:fl_clash/common/app_proxy/app_proxy_compiler.dart';
import 'package:fl_clash/common/app_proxy/app_proxy_fingerprint.dart';
import 'package:fl_clash/common/app_proxy/app_proxy_path.dart';
import 'package:fl_clash/common/app_proxy/multi_subscription.dart';
import 'package:fl_clash/common/recipe.dart';
import 'package:fl_clash/models/app_proxy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Map<String, Object?> _primaryDoc({
  List<Map<String, Object?>> groups = const [
    {
      'name': 'Proxy',
      'type': 'select',
      'proxies': ['HK', 'DIRECT'],
    },
  ],
  Map<String, Object?> proxyProviders = const {},
  Map<String, Object?> ruleProviders = const {},
  Map<String, Object?> dns = const {},
}) => {
  'proxies': const [
    {'name': 'HK', 'type': 'ss', 'server': 'hk.example', 'port': 443},
  ],
  'proxy-groups': groups,
  if (proxyProviders.isNotEmpty) 'proxy-providers': proxyProviders,
  if (ruleProviders.isNotEmpty) 'rule-providers': ruleProviders,
  if (dns.isNotEmpty) 'dns': dns,
  'rules': const ['DOMAIN-SUFFIX,cn,DIRECT', 'MATCH,Proxy'],
};

Map<String, Object?> _httpRule(String file, String format) => {
  'type': 'http',
  'url': 'https://example.invalid/$file',
  'behavior': 'domain',
  'format': format,
};

SecondaryProfileSource _sub2() => SecondaryProfileSource(
  profileId: 2,
  label: 'Sub2',
  providersDir: p.join('providers', 'sub2'),
  doc: {
    'proxies': const [
      {'name': 'US', 'type': 'ss', 'server': 'us.example', 'port': 443},
      {
        'name': 'Relay',
        'type': 'ss',
        'server': 'r.example',
        'port': 443,
        'dialer-proxy': 'US',
      },
    ],
    'proxy-groups': const [
      {
        'name': 'Auto',
        'type': 'url-test',
        'include-all-proxies': true,
        'include-all-providers': true,
        'filter': '^US`^(?i)relay',
      },
      {
        'name': 'Select',
        'type': 'select',
        'proxies': ['Auto', 'DIRECT'],
      },
    ],
    'proxy-providers': const {
      'ProvA': {
        'type': 'http',
        'url': 'https://example.invalid/p.yaml',
        'override': {'additional-prefix': 'P-'},
      },
    },
    'rule-providers': {
      'Shared': _httpRule('s.yaml', 'yaml'),
      'Extra': _httpRule('e.mrs', 'mrs'),
    },
    'rules': const [
      'RULE-SET,Shared,Select',
      'RULE-SET,Extra,Auto',
      'MATCH,Select',
    ],
    'dns': const {
      'enable': true,
      'nameserver-policy': {
        '+.conflict.example': '1.1.1.1',
        '+.sec.example': '8.8.8.8',
      },
    },
  },
);

AppProxyCompilationResult _run(
  AppProxyMode mode,
  List<AppProxyRule> rules, {
  AppProxyDefaultOutbound def = const AppProxyDefaultOutbound(),
  Map<String, AppProxyScope> profiles = const {},
  Map<int, SecondaryProfileSource> sub = const {},
  bool android = false,
}) => compileAppProxy(
  config: AppProxyProps(
    mode: mode,
    globalScope: AppProxyScope(rules: rules, defaultOutbound: def),
    profileScopes: profiles,
  ),
  activeProfileId: 1,
  primaryDoc: _primaryDoc(),
  addedRawRules: const [],
  secondaryProfiles: sub,
  isAndroid: android,
);

AppProxyRule _r(
  String id,
  String key, {
  AppProxyMatchMode m = AppProxyMatchMode.processName,
  String? d,
  AppProxyTarget t = AppProxyTarget.followTarget,
  AppProxyRouteMode rt = AppProxyRouteMode.followRules,
  bool rej = true,
  bool udp = true,
  List<AppProxyCustomRule> c = const [],
}) => AppProxyRule(
  id: id,
  appKey: key,
  matchMode: m,
  matchDirectory: d,
  target: t,
  routeMode: rt,
  rejectMissing: rej,
  udp: udp,
  customRules: c,
);

Object? _p(List<PatchEntry> patches, String k) =>
    patches.singleWhere((e) => e.path.length == 1 && e.path[0] == k).value;

void main() {
  group('path helpers', () {
    test('detectSuggestedMatchDir handles versioned and wrapper dirs', () {
      const cases = [
        (r'C:\Program Files\App\app-1.2.3\MyApp.exe', r'C:\Program Files\App'),
        (r'C:\Apps\VSCode\v1.95.0\bin\code.exe', r'C:\Apps\VSCode'),
        ('/opt/electron/app-2.0.1/app/helper', '/opt/electron'),
        ('/Applications/Foo.app/1.4.2/Contents/MacOS', null),
        ('/opt/demo/2.4.0/MacOS/Demo', '/opt/demo'),
        ('/usr/bin/curl', null),
      ];
      for (final (path, expected) in cases) {
        expect(detectSuggestedMatchDir(path), expected, reason: path);
      }
    });

    test('escapeRegexForRule escapes punctuation and rule delimiters', () {
      expect(
        escapeRegexForRule(r'a,b(c)d\e.f+g'),
        r'a\x2cb\x28c\x29d\\e\.f\+g',
      );
    });

    test('compareRuleSpecificity orders exact > dir > process > package', () {
      const d = AppProxyMatchMode.directoryImage;
      final sorted = [
        _r('5', 'com.example.a', m: AppProxyMatchMode.packageName),
        _r('4', 'a'),
        _r('3', 'a', m: d, d: '/opt/a'),
        _r('2', 'a', m: d, d: '/opt/a/b/c'),
        _r('1', '/usr/bin/a', m: AppProxyMatchMode.exactPath),
      ]..sort(compareRuleSpecificity);
      expect(sorted.map((r) => r.id), ['1', '2', '3', '4', '5']);
    });

    test('directoryContainsPath handles Windows case and separators', () {
      const win = r'C:\Program Files\App';
      expect(
        directoryContainsPath('$win\\', 'c:/program files/app/x.exe'),
        true,
      );
      expect(directoryContainsPath(win, r'C:\Program Files\App2\x.exe'), false);
      expect(directoryContainsPath('/opt/app/', '/opt/app/bin/run'), true);
      expect(directoryContainsPath('/opt/app', '/opt/app-beta/bin/run'), false);
    });

    test('ruleOverlapsBroader detects process, bundle, and dir overlap', () {
      const ex = AppProxyMatchMode.exactPath;
      const dir = AppProxyMatchMode.directoryImage;
      final proc = _r('p', 'Code.exe');
      final exact = _r('e', r'C:\Apps\VSCode\Code.exe', m: ex);
      final bnd = _r('b', 'Slack.app');
      final bndBin = _r(
        'bn',
        '/Applications/Slack.app/Contents/MacOS/Slack',
        m: ex,
      );
      final d1 = _r('d', 'app.exe', m: dir, d: r'C:\Apps\Suite');
      final d2 = _r('dn', 'app.exe', m: dir, d: r'C:\Apps\Suite\v2');
      expect(ruleOverlapsBroader(exact, proc), true);
      expect(ruleOverlapsBroader(bndBin, bnd), true);
      expect(ruleOverlapsBroader(d2, d1), true);
      expect(ruleOverlapsBroader(d1, d2), false);
      expect(ruleOverlapsBroader(exact, exact), false);
    });

    test('validateAppProxyRule checks key, directory, and custom rules', () {
      const k = AppProxyCustomRuleKind.domain;
      expect(
        validateAppProxyRule(_r('1', '  '), isAndroid: false),
        AppProxyRuleValidationIssue.emptyAppKey,
      );
      expect(
        validateAppProxyRule(
          _r('2', 'a.exe', m: AppProxyMatchMode.directoryImage, d: 'rel/dir'),
          isAndroid: false,
        ),
        AppProxyRuleValidationIssue.invalidDirectory,
      );
      expect(
        validateAppProxyRule(
          _r(
            '3',
            'a.exe',
            c: const [AppProxyCustomRule(kind: k, value: ' ')],
          ),
          isAndroid: false,
        ),
        AppProxyRuleValidationIssue.invalidCustomRule,
      );
      final ok = _r(
        '4',
        'com.example.app',
        m: AppProxyMatchMode.packageName,
        c: const [AppProxyCustomRule(kind: k, value: '', enabled: false)],
      );
      expect(validateAppProxyRule(ok, isAndroid: true), isNull);
    });
  });

  group('fingerprints and catalog', () {
    test('computeNodeFingerprint ignores key order and node name', () {
      final a = computeNodeFingerprint({
        'name': 'A',
        'type': 'ss',
        'server': 'example.com',
        'opts': {'b': 2, 'a': 1},
      });
      final b = computeNodeFingerprint({
        'opts': {'a': 1, 'b': 2},
        'server': 'example.com',
        'type': 'ss',
        'name': 'B',
      });
      final c = computeNodeFingerprint({
        'name': 'A',
        'type': 'ss',
        'server': 'x',
      });
      expect(a, b);
      expect(a, isNot(c));
    });

    test('extractOutboundCatalog skips builtins, synthesized, rematch', () {
      final catalog = extractOutboundCatalog(const {
        'proxies': [
          {'name': 'HK', 'type': 'ss', 'server': 'hk', 'port': 443},
          {'name': 'DIRECT', 'type': 'direct'},
          {'name': 'flc-sub-abc-HK', 'type': 'ss'},
          {'name': 'flc-app-entry', 'type': 'rematch'},
          {'name': 'RematchOnly', 'type': 'rematch'},
        ],
        'proxy-groups': [
          {'name': 'Proxy', 'type': 'select'},
          {'name': 'COMPATIBLE', 'type': 'select'},
          {'name': 'flc-sub-abc-Auto', 'type': 'url-test'},
        ],
        'proxy-providers': {
          'P1': {'type': 'file'},
        },
      });
      expect(catalog.nodes.keys, ['HK']);
      expect(catalog.groups, {'Proxy': 'select'});
      expect(catalog.hasProxyProviders, true);
    });

    test('prefix helpers classify names and avoid collisions', () {
      expect(isSynthesizedAppProxyName('flc-sub-12345678-HK'), true);
      expect(isSynthesizedAppProxyName('flc-app-follow-primary'), true);
      expect(isSynthesizedAppProxyName('Proxy'), false);
      expect(isBuiltinProxyTarget('direct'), true);
      expect(isBuiltinProxyTarget('REJECT-DROP'), true);
      expect(isBuiltinProxyTarget('Proxy'), false);
      final first = allocateSecondaryPrefix(2, const {});
      final second = allocateSecondaryPrefix(2, {'${first}HK'});
      expect(second, isNot(first));
      expect(second, startsWith(first));
    });
  });

  group('multi-subscription synthesis', () {
    test('prefixes resources, isolates groups, dedups rules, merges dns', () {
      final primary = _primaryDoc(
        groups: const [
          {'name': 'Expanded', 'type': 'select', 'include-all': true},
          {
            'name': 'BadFilter',
            'type': 'select',
            'include-all-proxies': true,
            'filter': '[unclosed',
          },
        ],
        proxyProviders: const {
          'PrimaryProv': {'type': 'file', 'path': 'p.yaml'},
        },
        ruleProviders: {'PrimaryShared': _httpRule('s.yaml', 'yaml')},
        dns: const {
          'enable': true,
          'nameserver-policy': {'+.conflict.example': '9.9.9.9'},
        },
      );
      final res = synthesizeMultiSubscription(
        primaryDoc: primary,
        referencedProfileIds: {2},
        secondaryProfiles: {2: _sub2()},
        occupied: collectOccupiedNames(primary),
      );
      final sec = res.profiles[2]!;
      final pfx = sec.prefix;
      final esc = RegExp.escape(pfx);
      final relay = res.addedProxies.firstWhere(
        (e) => e['name'] == '${pfx}Relay',
      );
      expect(relay['dialer-proxy'], '${pfx}US');
      final entry = res.addedProxies.firstWhere(
        (e) => e['name'] == sec.entryProxyName,
      );
      expect(
        [entry['type'], entry['target-sub-rule']],
        ['rematch', '${pfx}rules'],
      );
      final prov = res.addedProxyProviders['${pfx}ProvA']!;
      expect((prov['override']! as Map)['additional-prefix'], '${pfx}P-');
      expect(prov['path'].toString(), contains('providers'));
      final exp = res.updatedPrimaryGroups!.firstWhere(
        (g) => g['name'] == 'Expanded',
      );
      expect(
        [exp['proxies'], exp['use']],
        [
          ['HK'],
          ['PrimaryProv'],
        ],
      );
      expect(exp.containsKey('include-all'), false);
      final bad = res.updatedPrimaryGroups!.firstWhere(
        (g) => g['name'] == 'BadFilter',
      );
      expect(bad['exclude-filter'], contains('flc-sub-|flc-app-'));
      final auto = res.addedGroups.firstWhere((g) => g['name'] == '${pfx}Auto');
      expect([auto['hidden'], auto['lazy']], [true, true]);
      expect(
        [auto['proxies'], auto['use']],
        [
          ['${pfx}Relay', '${pfx}US'],
          ['${pfx}ProvA'],
        ],
      );
      expect(auto['filter'], '^${esc}US`^(?i)${esc}relay');
      expect(res.addedRuleProviders.keys, ['${pfx}Extra']);
      expect(res.addedSubRules['${pfx}rules'], [
        'RULE-SET,PrimaryShared,${pfx}Select',
        'RULE-SET,${pfx}Extra,${pfx}Auto',
        'MATCH,${pfx}Select',
      ]);
      expect(res.mergedDnsPolicies, {'+.sec.example': '8.8.8.8'});
      expect(
        rewriteBacktickFilterAnchors('^HK`[^a]b`^US', 'p-'),
        '^p-HK`[^a]b`^p-US',
      );
    });
  });

  group('compileAppProxy modes and scopes', () {
    test('off returns inactive result with empty patches', () {
      final res = _run(AppProxyMode.off, const []);
      expect(res.active, false);
      expect(res.patches, isEmpty);
    });

    test('rules mode emits desktop, bundle, cross-sub, follow-primary', () {
      const force = AppProxyRouteMode.forceOutbound;
      final res = _run(
        AppProxyMode.rules,
        [
          _r(
            'ex',
            r'C:\Apps\T\t.exe',
            m: AppProxyMatchMode.exactPath,
            t: AppProxyTarget.group('Proxy'),
            rt: force,
          ),
          _r(
            'dir',
            'code.exe',
            m: AppProxyMatchMode.directoryImage,
            d: r'C:\Apps\VSCode',
            t: AppProxyTarget.node('HK'),
          ),
          _r('bnd', '/Applications/Slack.app/Contents/MacOS/Slack'),
          _r(
            'x',
            'cross.exe',
            t: AppProxyTarget.profile(2, name: 'Sub2'),
            rt: force,
          ),
        ],
        def: AppProxyDefaultOutbound(
          target: AppProxyTarget.group('Select', profileId: 2),
          routeMode: force,
        ),
        sub: {2: _sub2()},
      );
      final pfx = res.synthesizedPrefixes[2]!;
      final rules = _p(res.patches, 'rules')! as List;
      final subs = _p(res.patches, 'sub-rules')! as Map;
      expect(res.issues, isEmpty);
      expect(
        rules.any(
          (r) => '$r'.startsWith(
            r'PROCESS-PATH-REGEX,(?i:\AC:\\Apps\\T\\t\.exe\z),Proxy',
          ),
        ),
        true,
      );
      expect(
        rules.any((r) => '$r'.contains(r'(?:[^\\]+\\)*code\.exe\z')),
        true,
      );
      expect(
        rules.any(
          (r) =>
              '$r'.contains(r'Slack\.app/[^\x00]+\z)),flc-app-follow-primary'),
        ),
        true,
      );
      expect(rules, contains('PROCESS-NAME,cross.exe,${pfx}entry'));
      expect(rules.last, '$localCatchAllRule,${pfx}Select');
      expect(subs.containsKey(followPrimarySubRuleName), true);
      expect(res.resolvedRuntimeNames['x'], '${pfx}entry');
    });

    test('udp false does not block direct custom rules', () {
      final res = _run(AppProxyMode.rules, [
        _r(
          'p',
          'plain.exe',
          t: AppProxyTarget.node('HK'),
          rt: AppProxyRouteMode.forceOutbound,
          udp: false,
        ),
        _r(
          'wc',
          'custom.exe',
          t: AppProxyTarget.node('HK'),
          rt: AppProxyRouteMode.forceOutbound,
          udp: false,
          c: const [
            AppProxyCustomRule(
              kind: AppProxyCustomRuleKind.domainSuffix,
              value: 'local.test',
              target: AppProxyTarget.directTarget,
            ),
          ],
        ),
      ]);
      final rules = _p(res.patches, 'rules')! as List;
      final subs = _p(res.patches, 'sub-rules')! as Map;
      expect(
        rules,
        contains('AND,((NETWORK,UDP),(PROCESS-NAME,plain.exe)),REJECT'),
      );
      expect(rules, contains('PROCESS-NAME,plain.exe,HK'));
      final custom = subs.entries
          .singleWhere((e) => '${e.key}'.endsWith('-custom'))
          .value;
      expect(custom, [
        'DOMAIN-SUFFIX,local.test,DIRECT',
        'NETWORK,UDP,REJECT',
        'MATCH,HK',
      ]);
    });

    test('rejectMissing toggles between REJECT and follow-primary', () {
      AppProxyCompilationResult go(bool rej) => _run(AppProxyMode.rules, [
        _r(
          'm',
          'com.example.app',
          m: AppProxyMatchMode.packageName,
          t: AppProxyTarget.node('Gone'),
          rej: rej,
        ),
      ], android: true);
      final rejected = go(true);
      expect(rejected.issues.single.kind, AppProxyIssueKind.missingNode);
      expect(_p(rejected.patches, 'rules'), [
        'PROCESS-NAME,com.example.app,REJECT',
      ]);
      expect(_p(go(false).patches, 'rules'), [
        'SUB-RULE,(PROCESS-NAME,com.example.app),$followPrimarySubRuleName',
      ]);
    });

    test('whitelist, blacklist, scope override, and platform filtering', () {
      final rules = [
        _r('g', 'Browser.exe', t: AppProxyTarget.directTarget),
        _r(
          'a',
          'com.example.chat',
          m: AppProxyMatchMode.packageName,
          t: AppProxyTarget.group('Proxy'),
        ),
      ];
      final scopes = {
        '1': AppProxyScope(
          rules: [_r('s', 'browser.exe', t: AppProxyTarget.group('Proxy'))],
        ),
      };
      expect(
        _p(
          _run(AppProxyMode.whitelist, rules, profiles: scopes).patches,
          'rules',
        ),
        ['PROCESS-NAME,Browser.exe,DIRECT', '$localCatchAllRule,DIRECT'],
      );
      expect(
        _p(
          _run(
            AppProxyMode.blacklist,
            rules,
            profiles: scopes,
            android: true,
          ).patches,
          'rules',
        ),
        ['PROCESS-NAME,com.example.chat,DIRECT'],
      );
    });
  });
}
