part of '../action.dart';

@Riverpod(keepAlive: true)
class AppProxyAction extends _$AppProxyAction {
  @override
  void build() {}

  Future<bool> save(AppProxyProps next) async {
    ref.read(appProxySettingProvider.notifier).value = next;
    return ref.read(setupActionProvider.notifier).applyProfile();
  }

  Future<void> testTargetDelay(String runtimeProxyName) {
    return ref
        .read(proxiesActionProvider.notifier)
        .proxyDelayTest(Proxy(name: runtimeProxyName, type: ''));
  }

  Future<void> testTargetsDelay(List<String> runtimeProxyNames) {
    if (runtimeProxyNames.isEmpty) return Future.value();
    return ref.read(proxiesActionProvider.notifier).delayTest([
      for (final name in runtimeProxyNames) Proxy(name: name, type: ''),
    ]);
  }
}
