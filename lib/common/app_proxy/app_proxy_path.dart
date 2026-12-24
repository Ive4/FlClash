import 'package:collection/collection.dart';
import 'package:fl_clash/models/app_proxy.dart';

enum AppProxyRuleValidationIssue {
  emptyAppKey,
  invalidDirectory,
  invalidCustomRule,
}

final _windowsDrivePrefix = RegExp(r'^[a-zA-Z]:[\\/]');
final _versionSegment = RegExp(
  r'^(?:app[-_]?|ver(?:sion)?[-_]?|v)?\d+(?:\.\d+)+(?:[-+._][a-zA-Z0-9]+)*$',
  caseSensitive: false,
);
final _wrapperDirNames = {'bin', 'app', 'macos'};
final _regexEscapePattern = RegExp(r'[\\.*+?^${}|[\],()]');

String imageNameOf(String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return '';
  final index = trimmed.lastIndexOf(RegExp(r'[\\/]'));
  return index < 0 ? trimmed : trimmed.substring(index + 1);
}

bool isWindowsPath(String path) {
  final trimmed = path.trim();
  return _windowsDrivePrefix.hasMatch(trimmed) || trimmed.startsWith(r'\\');
}

bool isWindowsAppsPath(String path) {
  final normalized = path.trim().replaceAll('/', r'\').toLowerCase();
  return normalized.contains(r'\program files\windowsapps\');
}

String? parentDirectoryOf(String path) {
  var trimmed = path.trim();
  if (trimmed.isEmpty) return null;
  final windows = isWindowsPath(trimmed);
  final sep = windows ? r'\' : '/';
  while (trimmed.length > 1 &&
      (trimmed.endsWith(r'\') || trimmed.endsWith('/'))) {
    if (windows && RegExp(r'^[a-zA-Z]:[\\/]$').hasMatch(trimmed)) {
      return null;
    }
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  final index = trimmed.lastIndexOf(RegExp(r'[\\/]'));
  if (index < 0) return null;
  if (index == 0) {
    return windows ? null : '/';
  }
  final parent = trimmed.substring(0, index);
  if (windows && RegExp(r'^[a-zA-Z]:$').hasMatch(parent)) {
    return '$parent$sep';
  }
  if (windows && parent == r'\') {
    return null;
  }
  return parent;
}

bool isAbsoluteDirectoryPath(String dir) {
  final trimmed = dir.trim();
  if (trimmed.isEmpty) return false;
  if (isWindowsPath(trimmed)) return true;
  return trimmed.startsWith('/');
}

String? macosAppBundleName(String path) {
  final normalized = path.trim().replaceAll(r'\', '/');
  for (final segment in normalized.split('/')) {
    if (segment.toLowerCase().endsWith('.app') && segment.length > 4) {
      return segment.substring(0, segment.length - 4);
    }
  }
  return null;
}

String? processNameBundle(String value) {
  final trimmed = value.trim();
  if (trimmed.toLowerCase().endsWith('.app') && trimmed.length > 4) {
    return imageNameOf(trimmed.substring(0, trimmed.length - 4));
  }
  return macosAppBundleName(trimmed);
}

String? detectSuggestedMatchDir(String path) {
  var current = parentDirectoryOf(path);
  var skippedWrapper = false;
  while (current != null) {
    final name = imageNameOf(current);
    if (name.isEmpty) return null;
    if (_versionSegment.hasMatch(name)) {
      return parentDirectoryOf(current);
    }
    if (!skippedWrapper && _wrapperDirNames.contains(name.toLowerCase())) {
      skippedWrapper = true;
      current = parentDirectoryOf(current);
      continue;
    }
    return null;
  }
  return null;
}

String escapeRegexForRule(String literal) {
  return literal.replaceAllMapped(_regexEscapePattern, (match) {
    final ch = match.group(0)!;
    return switch (ch) {
      ',' => r'\x2c',
      '(' => r'\x28',
      ')' => r'\x29',
      _ => '\\$ch',
    };
  });
}

String normalizeDirectoryForCompare(String dir) {
  var trimmed = dir.trim();
  final windows = isWindowsPath(trimmed);
  if (windows) {
    trimmed = trimmed.replaceAll('/', r'\');
    while (trimmed.length > 3 && trimmed.endsWith(r'\')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed.toLowerCase();
  }
  while (trimmed.length > 1 && trimmed.endsWith('/')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  return trimmed;
}

String normalizePathForCompare(String path) {
  final trimmed = path.trim();
  if (isWindowsPath(trimmed)) {
    return trimmed.replaceAll('/', r'\').toLowerCase();
  }
  return trimmed;
}

String ruleIdentityKey(AppProxyRule rule) {
  return switch (rule.matchMode) {
    AppProxyMatchMode.packageName => 'pkg:${rule.appKey.trim().toLowerCase()}',
    AppProxyMatchMode.processName => 'name:${rule.appKey.trim().toLowerCase()}',
    AppProxyMatchMode.exactPath =>
      'path:${normalizePathForCompare(rule.appKey)}',
    AppProxyMatchMode.directoryImage =>
      'dir:${normalizeDirectoryForCompare(rule.matchDirectory ?? '')}|'
          '${imageNameOf(rule.appKey).toLowerCase()}',
  };
}

int directoryDepth(String? dir) {
  if (dir == null || dir.isEmpty) return 0;
  return dir.split(RegExp(r'[\\/]+')).where((part) => part.isNotEmpty).length;
}

int compareRuleSpecificity(AppProxyRule a, AppProxyRule b) {
  int rank(AppProxyMatchMode mode) => switch (mode) {
    AppProxyMatchMode.exactPath => 0,
    AppProxyMatchMode.directoryImage => 1,
    AppProxyMatchMode.processName => 2,
    AppProxyMatchMode.packageName => 3,
  };
  final rankDiff = rank(a.matchMode) - rank(b.matchMode);
  if (rankDiff != 0) return rankDiff;
  final depthDiff =
      directoryDepth(b.matchDirectory) - directoryDepth(a.matchDirectory);
  if (depthDiff != 0) return depthDiff;
  return compareNatural(a.appKey.toLowerCase(), b.appKey.toLowerCase());
}

bool directoryContainsPath(String dir, String path) {
  final normDir = normalizeDirectoryForCompare(dir);
  final normPath = normalizePathForCompare(path);
  if (normDir.isEmpty || normPath.isEmpty) return false;
  if (normPath == normDir) return true;
  final sep = isWindowsPath(dir) ? r'\' : '/';
  final prefix = normDir.endsWith(sep) ? normDir : '$normDir$sep';
  return normPath.startsWith(prefix);
}

bool ruleOverlapsBroader(AppProxyRule narrow, AppProxyRule broad) {
  switch (broad.matchMode) {
    case AppProxyMatchMode.exactPath:
    case AppProxyMatchMode.packageName:
      return false;
    case AppProxyMatchMode.processName:
      final narrowName = imageNameOf(narrow.appKey);
      final broadName = imageNameOf(broad.appKey);
      if (narrowName.toLowerCase() == broadName.toLowerCase()) {
        return true;
      }
      final broadBundle = processNameBundle(broad.appKey);
      if (broadBundle == null) return false;
      final narrowBundle = macosAppBundleName(narrow.appKey);
      if (narrowBundle != null &&
          narrowBundle.toLowerCase() == broadBundle.toLowerCase()) {
        return true;
      }
      final stripped = narrowName.toLowerCase().endsWith('.app')
          ? narrowName.substring(0, narrowName.length - 4)
          : narrowName;
      return narrow.matchMode == AppProxyMatchMode.processName &&
          !narrow.appKey.contains(RegExp(r'[\\/]')) &&
          stripped.toLowerCase() == broadBundle.toLowerCase();
    case AppProxyMatchMode.directoryImage:
      final broadDir = broad.matchDirectory;
      if (broadDir == null || broadDir.isEmpty) return false;
      final narrowName = imageNameOf(narrow.appKey);
      final broadName = imageNameOf(broad.appKey);
      final sameName = isWindowsPath(broadDir)
          ? narrowName.toLowerCase() == broadName.toLowerCase()
          : narrowName == broadName;
      if (!sameName) return false;
      return switch (narrow.matchMode) {
        AppProxyMatchMode.exactPath => directoryContainsPath(
          broadDir,
          narrow.appKey,
        ),
        AppProxyMatchMode.directoryImage =>
          narrow.matchDirectory != null &&
              directoryContainsPath(broadDir, narrow.matchDirectory!),
        AppProxyMatchMode.processName || AppProxyMatchMode.packageName => false,
      };
  }
}

AppProxyRuleValidationIssue? validateAppProxyRule(
  AppProxyRule rule, {
  required bool isAndroid,
}) {
  final key = rule.appKey.trim();
  if (key.isEmpty) {
    return AppProxyRuleValidationIssue.emptyAppKey;
  }
  if (!isAndroid && rule.matchMode == AppProxyMatchMode.directoryImage) {
    final dir = rule.matchDirectory?.trim() ?? '';
    if (!isAbsoluteDirectoryPath(dir)) {
      return AppProxyRuleValidationIssue.invalidDirectory;
    }
  }
  for (final custom in rule.customRules) {
    if (custom.enabled && custom.value.trim().isEmpty) {
      return AppProxyRuleValidationIssue.invalidCustomRule;
    }
  }
  return null;
}
