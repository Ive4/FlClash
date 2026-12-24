import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import 'app_proxy.dart';

@immutable
class TrayProfileSummary {
  const TrayProfileSummary({
    required this.id,
    required this.label,
    required this.isRemote,
  });

  final int id;
  final String label;
  final bool isRemote;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrayProfileSummary &&
          other.id == id &&
          other.label == label &&
          other.isRemote == isRemote;

  @override
  int get hashCode => Object.hash(id, label, isRemote);
}

@immutable
class TrayExtras {
  const TrayExtras({
    this.profiles = const [],
    this.currentProfileId,
    this.appProxyMode = AppProxyMode.off,
    this.appProxyRuleCount = 0,
    this.allowLan = false,
  });

  final List<TrayProfileSummary> profiles;
  final int? currentProfileId;
  final AppProxyMode appProxyMode;
  final int appProxyRuleCount;
  final bool allowLan;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrayExtras &&
          const ListEquality<TrayProfileSummary>().equals(
            other.profiles,
            profiles,
          ) &&
          other.currentProfileId == currentProfileId &&
          other.appProxyMode == appProxyMode &&
          other.appProxyRuleCount == appProxyRuleCount &&
          other.allowLan == allowLan;

  @override
  int get hashCode => Object.hash(
    const ListEquality<TrayProfileSummary>().hash(profiles),
    currentProfileId,
    appProxyMode,
    appProxyRuleCount,
    allowLan,
  );
}
