import 'package:fl_clash/common/app_proxy/app_proxy_compiler.dart';
import 'package:fl_clash/common/app_proxy/multi_subscription.dart';
import 'package:fl_clash/common/app_proxy/app_proxy_fingerprint.dart';
import 'package:fl_clash/common/recipe.dart';
import 'package:fl_clash/models/app_proxy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Object? _patch(List<PatchEntry> patches, String key) =>
    patches.singleWhere((e) => e.path.length == 1 && e.path[0] == key).value;

void main() {
  group('UDP guard ordering and custom rules', () {
    test(
      'follow-rules emits UDP guards inline without hoisting over DIRECT',
      () {
        final res = compileAppProxy(
          config: AppProxyProps(
            mode: AppProxyMode.rules,
            globalScope: AppProxyScope(
              rules: [
                AppProxyRule(
                  id: 'r1',
                  appKey: 'app.exe',
                  target: AppProxyTarget.group('Proxy'),
                  routeMode: AppProxyRouteMode.followRules,
                  udp: false,
                ),
              ],
            ),
          ),
          activeProfileId: 1,
          primaryDoc: const {
            'proxies': [
              {'name': 'HK', 'type': 'ss', 'server': 'hk.example', 'port': 443},
            ],
            'proxy-groups': [
              {
                'name': 'Proxy',
                'type': 'select',
                'proxies': ['HK', 'DIRECT'],
              },
            ],
            'rules': [
              'DOMAIN-SUFFIX,direct.example,DIRECT',
              'DOMAIN-SUFFIX,proxied.example,OldGroup',
              'MATCH,OldGroup',
            ],
          },
          addedRawRules: const [],
          secondaryProfiles: const {},
          isAndroid: false,
        );
        final subRules = _patch(res.patches, 'sub-rules')! as Map;
        final follow = subRules['${appProxyInternalPrefixBase}r0-follow'];
        expect(follow, [
          'DOMAIN-SUFFIX,direct.example,DIRECT',
          'AND,((NETWORK,UDP),(DOMAIN-SUFFIX,proxied.example)),REJECT',
          'DOMAIN-SUFFIX,proxied.example,Proxy',
          'NETWORK,UDP,REJECT',
          'MATCH,Proxy',
        ]);
      },
    );

    test('custom rule with udp false guards non-direct targets inline', () {
      final res = compileAppProxy(
        config: AppProxyProps(
          mode: AppProxyMode.rules,
          globalScope: AppProxyScope(
            rules: [
              AppProxyRule(
                id: 'c1',
                appKey: 'game.exe',
                target: AppProxyTarget.node('HK'),
                routeMode: AppProxyRouteMode.forceOutbound,
                udp: false,
                customRules: [
                  const AppProxyCustomRule(
                    kind: AppProxyCustomRuleKind.domainSuffix,
                    value: 'lan.test',
                    target: AppProxyTarget.directTarget,
                  ),
                  AppProxyCustomRule(
                    kind: AppProxyCustomRuleKind.domainSuffix,
                    value: 'api.test',
                    target: AppProxyTarget.group('Proxy'),
                  ),
                  const AppProxyCustomRule(
                    kind: AppProxyCustomRuleKind.dstPort,
                    value: '53',
                    target: AppProxyTarget.rejectTarget,
                  ),
                ],
              ),
            ],
          ),
        ),
        activeProfileId: 1,
        primaryDoc: const {
          'proxies': [
            {'name': 'HK', 'type': 'ss', 'server': 'hk.example', 'port': 443},
          ],
          'proxy-groups': [
            {
              'name': 'Proxy',
              'type': 'select',
              'proxies': ['HK', 'DIRECT'],
            },
          ],
          'rules': ['MATCH,Proxy'],
        },
        addedRawRules: const [],
        secondaryProfiles: const {},
        isAndroid: false,
      );
      final subRules = _patch(res.patches, 'sub-rules')! as Map;
      final custom = subRules['${appProxyInternalPrefixBase}r0-custom'];
      expect(custom, [
        'DOMAIN-SUFFIX,lan.test,DIRECT',
        'AND,((NETWORK,UDP),(DOMAIN-SUFFIX,api.test)),REJECT',
        'DOMAIN-SUFFIX,api.test,Proxy',
        'DST-PORT,53,REJECT',
        'NETWORK,UDP,REJECT',
        'MATCH,HK',
      ]);
    });
  });

  group('multi-subscription regressions', () {
    test('respects exclude-filter and exclude-type on expanded groups', () {
      const primary = {
        'proxies': [
          {'name': 'HK-Fast', 'type': 'ss'},
          {'name': 'HK-Drop', 'type': 'ss'},
          {'name': 'VM', 'type': 'vmess'},
        ],
        'proxy-groups': [
          {
            'name': 'PrimaryAll',
            'type': 'select',
            'include-all-proxies': true,
            'exclude-filter': 'Drop',
            'exclude-type': 'VMESS',
          },
        ],
        'rules': ['MATCH,PrimaryAll'],
      };
      final secondary = SecondaryProfileSource(
        profileId: 2,
        label: 'Sub2',
        providersDir: p.join('providers', 'sub2'),
        doc: const {
          'proxies': [
            {'name': 'US-Fast', 'type': 'ss'},
            {'name': 'US-Drop', 'type': 'ss'},
            {'name': 'TR', 'type': 'trojan'},
          ],
          'proxy-groups': [
            {
              'name': 'SecFiltered',
              'type': 'select',
              'include-all-proxies': true,
              'exclude-filter': 'Drop',
              'exclude-type': 'trojan|vless',
            },
            {
              'name': 'SecBadFilter',
              'type': 'select',
              'include-all-proxies': true,
              'filter': '[unclosed',
              'exclude-filter': 'Drop',
              'exclude-type': 'trojan',
            },
          ],
          'rules': ['MATCH,SecFiltered'],
        },
      );
      final res = synthesizeMultiSubscription(
        primaryDoc: primary,
        referencedProfileIds: {2},
        secondaryProfiles: {2: secondary},
        occupied: collectOccupiedNames(primary),
      );
      final pfx = res.profiles[2]!.prefix;
      final primaryAll = res.updatedPrimaryGroups!.single;
      expect(primaryAll['proxies'], ['HK-Fast']);
      expect(primaryAll.containsKey('include-all-proxies'), isFalse);

      final secFiltered = res.addedGroups.firstWhere(
        (g) => g['name'] == '${pfx}SecFiltered',
      );
      expect(secFiltered['proxies'], ['${pfx}US-Fast']);
      expect(secFiltered.containsKey('include-all-proxies'), isFalse);

      final secBad = res.addedGroups.firstWhere(
        (g) => g['name'] == '${pfx}SecBadFilter',
      );
      expect(secBad['proxies'], ['${pfx}US-Fast']);
      expect(secBad.containsKey('include-all-proxies'), isFalse);
      expect(secBad.containsKey('include-all'), isFalse);
    });

    test('prefixes SUB-RULE rule-sets, rematch targets, and \\A anchors', () {
      const primary = {
        'proxies': [
          {'name': 'HK', 'type': 'direct'},
        ],
        'proxy-groups': [
          {
            'name': 'Proxy',
            'type': 'select',
            'proxies': ['HK'],
          },
        ],
        'rules': ['MATCH,Proxy'],
      };
      final secondary = SecondaryProfileSource(
        profileId: 2,
        label: 'Sub2',
        providersDir: p.join('providers', 'sub2'),
        doc: const {
          'proxies': [
            {'name': 'US', 'type': 'direct'},
            {
              'name': 'ExistingRematch',
              'type': 'rematch',
              'target-sub-rule': 'block',
            },
          ],
          'proxy-groups': [
            {
              'name': 'Select',
              'type': 'select',
              'proxies': ['US'],
            },
          ],
          'rule-providers': {
            'ads': {
              'type': 'http',
              'url': 'https://example.invalid/ads.yaml',
              'behavior': 'domain',
              'format': 'yaml',
            },
          },
          'sub-rules': {
            'block': ['MATCH,REJECT'],
          },
          'rules': ['SUB-RULE,(RULE-SET,ads),block', 'MATCH,Select'],
        },
      );
      final res = synthesizeMultiSubscription(
        primaryDoc: primary,
        referencedProfileIds: {2},
        secondaryProfiles: {2: secondary},
        occupied: collectOccupiedNames(primary),
      );
      final pfx = res.profiles[2]!.prefix;
      final rematch = res.addedProxies.firstWhere(
        (proxy) => proxy['name'] == '${pfx}ExistingRematch',
      );
      expect(rematch['target-sub-rule'], '${pfx}block');
      expect(res.addedSubRules['${pfx}rules'], [
        'SUB-RULE,(RULE-SET,${pfx}ads),${pfx}block',
        'MATCH,${pfx}Select',
      ]);
      expect(
        rewriteBacktickFilterAnchors(r'\AHK`^US`[\A^]', 'p-'),
        r'\Ap-HK`^p-US`[\A^]',
      );
    });

    test('rewrites legacy FINAL and URL-REGEX rules for scope', () {
      expect(
        rewriteRuleForScope('FINAL,Proxy', prefix: 'sub-'),
        'MATCH,sub-Proxy',
      );
      expect(
        rewriteRuleForScope('FINAL,DIRECT', prefix: 'sub-'),
        'MATCH,DIRECT',
      );
      expect(
        rewriteRuleForScope(
          'URL-REGEX,^https://example\\.com,Proxy',
          prefix: 'sub-',
        ),
        'URL-REGEX,^https://example\\.com,sub-Proxy',
      );
    });
  });
}
