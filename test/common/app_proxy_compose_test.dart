import 'package:fl_clash/common/app_proxy/app_proxy_compiler.dart';
import 'package:fl_clash/common/app_proxy/multi_subscription.dart';
import 'package:fl_clash/models/app_proxy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/core_compose.dart';

Map<String, Object?> _primaryDoc() => {
  'proxies': [
    {'name': 'HK', 'type': 'direct'},
  ],
  'proxy-groups': [
    {
      'name': 'Proxy',
      'type': 'select',
      'proxies': ['HK', 'DIRECT'],
    },
    {'name': 'All', 'type': 'select', 'include-all-proxies': true},
  ],
  'rules': ['DOMAIN-SUFFIX,cn,DIRECT', 'MATCH,Proxy'],
};

SecondaryProfileSource _secondarySource() => SecondaryProfileSource(
  profileId: 2,
  label: 'Sub2',
  providersDir: p.join('providers', 'sub2'),
  doc: {
    'proxies': [
      {'name': 'US', 'type': 'direct'},
      {'name': 'JP', 'type': 'direct'},
    ],
    'proxy-groups': [
      {'name': 'SubSelect', 'type': 'select', 'include-all-proxies': true},
    ],
    'rules': ['DOMAIN-SUFFIX,jp.example,JP', 'MATCH,SubSelect'],
  },
);

void main() {
  group('app proxy composition with concord', () {
    composedTest(
      'rules with cross-sub node, group, and whole profile',
      () async {
        final compiled = compileAppProxy(
          config: AppProxyProps(
            mode: AppProxyMode.rules,
            globalScope: AppProxyScope(
              rules: [
                AppProxyRule(
                  id: 'node',
                  appKey: 'node-app.exe',
                  target: AppProxyTarget.node('US', profileId: 2),
                  routeMode: AppProxyRouteMode.forceOutbound,
                ),
                AppProxyRule(
                  id: 'group',
                  appKey: 'group-app.exe',
                  target: AppProxyTarget.group('SubSelect', profileId: 2),
                  routeMode: AppProxyRouteMode.followRules,
                ),
                AppProxyRule(
                  id: 'profile',
                  appKey: 'profile-app.exe',
                  target: AppProxyTarget.profile(2, name: 'Sub2'),
                  routeMode: AppProxyRouteMode.forceOutbound,
                ),
              ],
            ),
          ),
          activeProfileId: 1,
          primaryDoc: _primaryDoc(),
          addedRawRules: const [],
          secondaryProfiles: {2: _secondarySource()},
          isAndroid: false,
        );
        expect(compiled.issues, isEmpty);
        final composed = await composedByCore(_primaryDoc(), compiled.patches);
        final prefix = compiled.synthesizedPrefixes[2]!;
        final rules = composed['rules'] as List;
        expect(rules, contains('PROCESS-NAME,node-app.exe,${prefix}US'));
        expect(rules, contains('PROCESS-NAME,profile-app.exe,${prefix}entry'));
        final proxies = composed['proxies'] as List;
        expect(
          proxies.any(
            (entry) =>
                entry is Map &&
                entry['name'] == '${prefix}entry' &&
                entry['type'] == 'rematch',
          ),
          isTrue,
        );
        final allGroup = (composed['proxy-groups'] as List)
            .cast<Map>()
            .firstWhere((group) => group['name'] == 'All');
        expect(allGroup['proxies'], ['HK']);
      },
    );

    composedTest('whitelist composes with direct catch-all', () async {
      final compiled = compileAppProxy(
        config: const AppProxyProps(
          mode: AppProxyMode.whitelist,
          globalScope: AppProxyScope(
            rules: [
              AppProxyRule(
                id: 'allowed',
                appKey: 'browser.exe',
                target: AppProxyTarget(
                  kind: AppProxyTargetKind.group,
                  name: 'Proxy',
                ),
                routeMode: AppProxyRouteMode.forceOutbound,
              ),
            ],
          ),
        ),
        activeProfileId: 1,
        primaryDoc: _primaryDoc(),
        addedRawRules: const [],
        secondaryProfiles: const {},
        isAndroid: false,
      );
      final composed = await composedByCore(_primaryDoc(), compiled.patches);
      final rules = composed['rules'] as List;
      expect(rules.take(2), [
        'PROCESS-NAME,browser.exe,Proxy',
        '$localCatchAllRule,DIRECT',
      ]);
    });

    composedTest('blacklist composes direct overrides', () async {
      final compiled = compileAppProxy(
        config: const AppProxyProps(
          mode: AppProxyMode.blacklist,
          globalScope: AppProxyScope(
            rules: [
              AppProxyRule(
                id: 'direct',
                appKey: 'updater.exe',
                target: AppProxyTarget(
                  kind: AppProxyTargetKind.group,
                  name: 'Proxy',
                ),
              ),
            ],
          ),
        ),
        activeProfileId: 1,
        primaryDoc: _primaryDoc(),
        addedRawRules: const [],
        secondaryProfiles: const {},
        isAndroid: false,
      );
      final composed = await composedByCore(_primaryDoc(), compiled.patches);
      expect(
        (composed['rules'] as List).first,
        'PROCESS-NAME,updater.exe,DIRECT',
      );
    });

    composedTest(
      'customRules with udp false composes valid sub-rule',
      () async {
        final compiled = compileAppProxy(
          config: const AppProxyProps(
            mode: AppProxyMode.rules,
            globalScope: AppProxyScope(
              rules: [
                AppProxyRule(
                  id: 'custom',
                  appKey: 'game.exe',
                  target: AppProxyTarget(
                    kind: AppProxyTargetKind.node,
                    name: 'HK',
                  ),
                  routeMode: AppProxyRouteMode.forceOutbound,
                  udp: false,
                  customRules: [
                    AppProxyCustomRule(
                      kind: AppProxyCustomRuleKind.domainSuffix,
                      value: 'local.test',
                      target: AppProxyTarget.directTarget,
                    ),
                  ],
                ),
              ],
            ),
          ),
          activeProfileId: 1,
          primaryDoc: _primaryDoc(),
          addedRawRules: const [],
          secondaryProfiles: const {},
          isAndroid: false,
        );
        final composed = await composedByCore(_primaryDoc(), compiled.patches);
        final subRules = composed['sub-rules'] as Map;
        final customEntry = subRules.entries.singleWhere(
          (entry) => '${entry.key}'.endsWith('-custom'),
        );
        expect(customEntry.value, [
          'DOMAIN-SUFFIX,local.test,DIRECT',
          'NETWORK,UDP,REJECT',
          'MATCH,HK',
        ]);
      },
    );

    composedTest('off produces zero diff from unpatched config', () async {
      final doc = _primaryDoc();
      final compiled = compileAppProxy(
        config: const AppProxyProps(),
        activeProfileId: 1,
        primaryDoc: doc,
        addedRawRules: const [],
        secondaryProfiles: const {},
        isAndroid: false,
      );
      expect(compiled.patches, isEmpty);
      expect(
        await composedByCore(doc, compiled.patches),
        await unpatchedByCore(doc),
      );
    });
  });
}
