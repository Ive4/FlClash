import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/foundation.dart' show VoidCallback, visibleForTesting;
import 'package:native/tray.dart';

import 'app_localizations.dart';
import 'l10n_labels.dart';
import 'app_ports.dart';
import 'constant.dart';
import 'keyboard.dart';
import 'print.dart';
import 'provider_reader.dart';
import 'system.dart';
import 'window.dart';

part 'tray_extras.dart';

/// Past about 40 rows macOS scrolls a menu; 100 is a submenu's usable limit.
const trayGroupItemLimit = 100;

class AppTray implements TrayPort {
  static AppTray? _instance;

  final bool isMacOS;
  final bool isWindows;

  bool _isShutDown = false;
  bool _isVisible = false;

  AppTray._internal({required this.isMacOS, required this.isWindows});

  factory AppTray() {
    _instance ??= AppTray._internal(
      isMacOS: system.isMacOS,
      isWindows: system.isWindows,
    );
    return _instance!;
  }

  @visibleForTesting
  factory AppTray.forPlatform({
    required bool isMacOS,
    required bool isWindows,
  }) {
    return AppTray._internal(isMacOS: isMacOS, isWindows: isWindows);
  }

  String get _trayIconSuffix {
    return isWindows ? 'ico' : 'png';
  }

  @override
  bool get listsGroups => true;

  bool _isTemplate(bool monochrome) => isMacOS && monochrome;

  String _trayIconDir(bool monochrome) {
    if (isWindows) {
      return 'assets/images/tray/windows';
    }
    return _isTemplate(monochrome)
        ? 'assets/images/tray/macos'
        : 'assets/images/tray/unix';
  }

  String getTrayIcon({
    required bool isStart,
    required bool tunEnable,
    required bool developerBuild,
    bool monochrome = true,
  }) {
    final status = switch ((
      developerBuild,
      _isTemplate(monochrome) || !isStart,
      tunEnable,
    )) {
      (true, _, _) => 4,
      (false, true, _) => 1,
      (false, false, false) => 2,
      (false, false, true) => 3,
    };
    return '${_trayIconDir(monochrome)}/status_$status.$_trayIconSuffix';
  }

  @override
  Future<void> shutdown() async {
    _isShutDown = true;
    _isVisible = false;
    // Removing a status item makes macOS forget where the user dragged it in
    // the menu bar; one that goes away with the process keeps its place.
    if (isMacOS) {
      return;
    }
    await Tray.instance.hide();
  }

  @override
  Future<void> update({
    required TrayState trayState,
    required Traffic traffic,
    required ProviderReader read,
  }) async {
    if (_isShutDown) {
      return;
    }
    if (!trayState.showTrayIcon) {
      _isVisible = false;
      await Tray.instance.hide();
      return;
    }
    final showIcon = !isMacOS || trayState.trayDisplayMode.showIcon;
    final showSpeed = isMacOS && trayState.trayDisplayMode.showSpeed;
    if (showSpeed) {
      await Tray.instance.setTitle(traffic.trayTitle);
    }
    final imageMissing = await Tray.instance.show(
      TraySpec(
        icon: showIcon
            ? TrayIcon.asset(
                getTrayIcon(
                  isStart: trayState.isStart && !trayState.suspended,
                  tunEnable: trayState.tunActive,
                  developerBuild: trayState.developerBuild,
                  monochrome: trayState.monochromeTrayIcon,
                ),
                isTemplate: _isTemplate(trayState.monochromeTrayIcon),
                size: isMacOS ? 18 : 16,
              )
            : null,
        toolTip: trayState.developerBuild
            ? '${appTitle(developerBuild: true)}\n'
                  '${currentAppLocalizations.developerNoSystemChanges}'
            : appName,
        menu: _buildMenu(trayState: trayState, read: read),
      ),
    );
    _isVisible = true;
    if (imageMissing != null) {
      commonPrint.log(
        'Tray shown without its icon image: $imageMissing',
        logLevel: LogLevel.error,
      );
    }
    if (isMacOS && !showSpeed) {
      await updateTitle(showTrayTitle: false, traffic: traffic);
    }
  }

  Future<void> updateTitle({
    required bool showTrayTitle,
    required Traffic traffic,
  }) async {
    if (_isShutDown || !isMacOS || !_isVisible) {
      return;
    }
    await Tray.instance.setTitle(showTrayTitle ? traffic.trayTitle : '');
  }

  List<TrayMenuItem> _buildMenu({
    required TrayState trayState,
    required ProviderReader read,
  }) {
    final commonAction = read(commonActionProvider.notifier);
    final systemAction = read(systemActionProvider.notifier);
    final setupAction = read(setupActionProvider.notifier);
    final appLocalizations = currentAppLocalizations;
    String? shortcut(HotAction action) => _shortcut(trayState, action);
    final showItem = TrayMenuAction(
      label: appLocalizations.show,
      detail: shortcut(HotAction.view),
      onSelected: () {
        systemAction.restoreWindow();
        (windowPort ?? window)?.show();
      },
    );
    final exitItem = TrayMenuAction(
      label: appLocalizations.exit,
      detail: shortcut(HotAction.exit),
      onSelected: () {
        systemAction.handleExit();
      },
    );
    final modeSubmenu = TrayMenuSubmenu(
      label: appLocalizations.outboundMode,
      detail: trayState.mode.label,
      items: [
        for (final mode in Mode.values)
          TrayMenuCheckbox(
            label: mode.label,
            checked: mode == trayState.mode,
            detail: shortcut(switch (mode) {
              Mode.rule => HotAction.ruleMode,
              Mode.global => HotAction.globalMode,
              Mode.direct => HotAction.directMode,
            }),
            onSelected: () {
              setupAction.changeMode(mode);
            },
          ),
      ],
    );
    final groupItems = listsGroups
        ? _buildGroupMenu(trayState: trayState, read: read)
        : const <TrayMenuItem>[];

    return [
      showItem,
      TrayMenuCheckbox(
        label: trayState.isStart
            ? appLocalizations.stop
            : appLocalizations.start,
        checked: false,
        detail: shortcut(HotAction.start),
        onSelected: commonAction.toggleRunning,
      ),
      const TrayMenuSeparator(),
      modeSubmenu,
      if (groupItems.isNotEmpty)
        TrayMenuSubmenu(label: appLocalizations.proxies, items: groupItems),
      ..._buildProfilesMenu(trayState: trayState, read: read),
      ..._buildAppProxyMenu(trayState: trayState, read: read),
      const TrayMenuSeparator(),
      if (trayState.isStart) ...[
        TrayMenuCheckbox(
          label: appLocalizations.tun,
          checked: trayState.tunEnable,
          detail: shortcut(HotAction.tun),
          onSelected: systemAction.updateTun,
        ),
        TrayMenuCheckbox(
          label: appLocalizations.systemProxy,
          checked: trayState.systemProxy,
          detail: shortcut(HotAction.proxy),
          onSelected: systemAction.updateSystemProxy,
        ),
      ],
      TrayMenuSubmenu(
        label: appLocalizations.more,
        items: [
          TrayMenuAction(
            label: appLocalizations.copyEnvVar,
            detail: shortcut(HotAction.copyEnv),
            onSelected: systemAction.copyProxyEnv,
          ),
          if (trayState.isStart) ...[
            const TrayMenuSeparator(),
            ..._buildRuntimeExtras(trayState: trayState, read: read),
          ],
        ],
      ),
      const TrayMenuSeparator(),
      exitItem,
    ];
  }

  String? _shortcut(TrayState trayState, HotAction action) {
    final hotKey = trayState.hotKeys[action];
    final key = hotKey?.key;
    if (hotKey == null || key == null) {
      return null;
    }
    return ShortcutLabels(
      isMacOS: isMacOS,
      isWindows: isWindows,
    ).text(hotKey.modifiers, key);
  }

  String? _delayText(int? delay) {
    if (delay == null) {
      return null;
    }
    return delay > 0
        ? '$delay'
        : delayFailureText(delay, currentAppLocalizations);
  }

  List<TrayMenuItem> _buildGroupMenu({
    required TrayState trayState,
    required ProviderReader read,
  }) {
    if (trayState.groups.isEmpty) {
      return const [];
    }
    final delays = read(trayDelaysProvider);
    final proxiesAction = read(proxiesActionProvider.notifier);
    final systemAction = read(systemActionProvider.notifier);
    return [
      for (final group in trayState.groups)
        _buildGroupSubmenu(
          group,
          selectedName: trayState.selectedNames[group.name],
          delays: delays.of(group.name),
          onSelected: (proxyName) {
            proxiesAction.changeProxy(
              groupName: group.name,
              proxyName: proxyName,
            );
          },
          onShowAll: () {
            systemAction.restoreWindow();
            (windowPort ?? window)?.show();
            read(currentPageLabelProvider.notifier).toPage(PageLabel.proxies);
          },
        ),
      const TrayMenuSeparator(),
      TrayMenuAction(
        label: HotAction.delayTest.label,
        detail: _shortcut(trayState, HotAction.delayTest),
        onSelected: () {
          proxiesAction.delayTestGroups(trayState.groups);
        },
      ),
    ];
  }

  TrayMenuSubmenu _buildGroupSubmenu(
    Group group, {
    required String? selectedName,
    required Map<String, int> delays,
    required void Function(String proxyName) onSelected,
    required VoidCallback onShowAll,
  }) {
    final proxies = group.all;
    final truncated = proxies.length > trayGroupItemLimit;
    final shown = truncated ? proxies.sublist(0, trayGroupItemLimit) : proxies;
    final pinned =
        truncated &&
            selectedName != null &&
            !shown.any((proxy) => proxy.name == selectedName) &&
            proxies.any((proxy) => proxy.name == selectedName)
        ? selectedName
        : null;
    TrayMenuCheckbox proxyItem(String name) => TrayMenuCheckbox(
      label: name,
      checked: selectedName == name,
      detail: _delayText(delays[name]),
      onSelected: () {
        onSelected(name);
      },
    );
    return TrayMenuSubmenu(
      label: group.name,
      detail: _delayText(delays[selectedName]),
      items: [
        if (pinned != null) proxyItem(pinned),
        for (final proxy in shown) proxyItem(proxy.name),
        if (truncated) ...[
          const TrayMenuSeparator(),
          TrayMenuAction(
            label: currentAppLocalizations.viewAllInApp(proxies.length),
            onSelected: onShowAll,
          ),
        ],
      ],
    );
  }
}

final appTray = system.isDesktop ? AppTray() : null;
