part of 'task.dart';

typedef TailnetProxies = ({
  Map<String, String> groups,
  Map<String, String> nodes,
});

extension TailnetTargets on TailnetProxies {
  bool contains(String name) =>
      groups.containsKey(name) || nodes.containsKey(name);
}

TailnetProxies tailnetProxiesOf(
  Map raw, {
  Iterable<String> extraReserved = const [],
}) {
  final reserved = {
    tailscaleOutbound,
    ...RuleTarget.rejectReplies,
    ...extraReserved,
  };
  Map<String, String> names(String key, Set<String> builtins) => {
    for (final entry in raw[key] as List? ?? const [])
      if (entry case {'name': final String name, 'type': final String type})
        if (name.trim().isNotEmpty &&
            !reserved.contains(name) &&
            !builtins.contains(name))
          name: type,
  };
  return (
    groups: names('proxy-groups', RuleTarget.baseTargets),
    nodes: names('proxies', RuleTarget.ruleTargets),
  );
}
