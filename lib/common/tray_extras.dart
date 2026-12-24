part of 'tray.dart';

extension _AppTrayExtras on AppTray {
  List<TrayMenuItem> _buildProfilesMenu({
    required TrayState trayState,
    required ProviderReader read,
  }) {
    final extras = trayState.extras;
    final profiles = extras.profiles;
    if (profiles.isEmpty) {
      return const [];
    }
    final l = currentAppLocalizations;
    final systemAction = read(systemActionProvider.notifier);
    TrayProfileSummary? activeProfile;
    for (final profile in profiles) {
      if (profile.id == extras.currentProfileId) {
        activeProfile = profile;
        break;
      }
    }
    final activeId = activeProfile?.id;
    final hasRemote = profiles.any((profile) => profile.isRemote);
    final activeIsRemote = activeProfile?.isRemote ?? false;
    return [
      TrayMenuSubmenu(
        label: l.profiles,
        detail: activeProfile?.label,
        items: [
          for (final profile in profiles)
            TrayMenuCheckbox(
              label: profile.label,
              checked: profile.id == extras.currentProfileId,
              onSelected: () => systemAction.selectProfile(profile.id),
            ),
          if (hasRemote) const TrayMenuSeparator(),
          if (activeIsRemote && activeId != null)
            TrayMenuAction(
              label: l.update,
              onSelected: () =>
                  unawaited(systemAction.updateProfileById(activeId)),
            ),
          if (hasRemote)
            TrayMenuAction(
              label: l.updateAllProfiles,
              onSelected: () => unawaited(systemAction.updateAllProfiles()),
            ),
          const TrayMenuSeparator(),
          TrayMenuAction(
            label: l.profiles,
            onSelected: () {
              systemAction.restoreWindow();
              (windowPort ?? window)?.show();
              read(
                currentPageLabelProvider.notifier,
              ).toPage(PageLabel.profiles);
            },
          ),
        ],
      ),
      const TrayMenuSeparator(),
    ];
  }

  List<TrayMenuItem> _buildAppProxyMenu({
    required TrayState trayState,
    required ProviderReader read,
  }) {
    final extras = trayState.extras;
    final l = currentAppLocalizations;
    final systemAction = read(systemActionProvider.notifier);
    String modeLabel(AppProxyMode mode) => switch (mode) {
      AppProxyMode.off => l.appProxyOff,
      AppProxyMode.rules => l.rules,
      AppProxyMode.whitelist => l.appProxyWhitelist,
      AppProxyMode.blacklist => l.appProxyBlacklist,
    };
    final activeLabel = modeLabel(extras.appProxyMode);
    final detail = extras.appProxyMode == AppProxyMode.off
        ? l.appProxyOff
        : extras.appProxyRuleCount > 0
        ? '$activeLabel (${extras.appProxyRuleCount})'
        : activeLabel;
    return [
      TrayMenuSubmenu(
        label: l.appProxy,
        detail: detail,
        items: [
          for (final mode in AppProxyMode.values)
            TrayMenuCheckbox(
              label: modeLabel(mode),
              checked: mode == extras.appProxyMode,
              onSelected: () => unawaited(systemAction.setAppProxyMode(mode)),
            ),
          const TrayMenuSeparator(),
          TrayMenuAction(
            label: l.appProxy,
            onSelected: () {
              systemAction.restoreWindow();
              (windowPort ?? window)?.show();
              read(
                currentPageLabelProvider.notifier,
              ).toPage(PageLabel.appProxy);
            },
          ),
        ],
      ),
      const TrayMenuSeparator(),
    ];
  }

  List<TrayMenuItem> _buildRuntimeExtras({
    required TrayState trayState,
    required ProviderReader read,
  }) {
    final l = currentAppLocalizations;
    final systemAction = read(systemActionProvider.notifier);
    return [
      TrayMenuCheckbox(
        label: l.allowLan,
        checked: trayState.extras.allowLan,
        onSelected: systemAction.updateAllowLan,
      ),
      TrayMenuAction(
        label: l.closeActiveConnections,
        onSelected: () => unawaited(systemAction.closeAllConnections()),
      ),
      TrayMenuAction(
        label: l.restartCore,
        onSelected: () => unawaited(systemAction.restartCore()),
      ),
    ];
  }
}
