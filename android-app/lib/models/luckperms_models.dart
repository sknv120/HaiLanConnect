class LpPermissionNode {
  final String key;
  final bool value;
  final bool temporary;
  final int expiryEpochSec;

  const LpPermissionNode({
    required this.key,
    required this.value,
    required this.temporary,
    required this.expiryEpochSec,
  });

  factory LpPermissionNode.fromJson(Map<String, dynamic> json) {
    return LpPermissionNode(
      key: (json['key'] ?? '').toString(),
      value: json['value'] != false,
      temporary: json['temporary'] == true,
      expiryEpochSec: (json['expiryEpochSec'] is num)
          ? (json['expiryEpochSec'] as num).toInt()
          : 0,
    );
  }
}

class LpGroupInfo {
  final String name;
  final String displayName;
  final int weight;
  final String prefix;
  final String suffix;
  final List<String> parents;
  final int permissionCount;
  final List<LpPermissionNode> permissions;

  const LpGroupInfo({
    required this.name,
    required this.displayName,
    required this.weight,
    required this.prefix,
    required this.suffix,
    required this.parents,
    required this.permissionCount,
    required this.permissions,
  });

  factory LpGroupInfo.fromJson(Map<String, dynamic> json) {
    final parentsRaw = json['parents'] as List? ?? const [];
    final permsRaw = json['permissions'] as List? ?? const [];
    return LpGroupInfo(
      name: (json['name'] ?? '').toString(),
      displayName: (json['displayName'] ?? json['name'] ?? '').toString(),
      weight: (json['weight'] is num) ? (json['weight'] as num).toInt() : 0,
      prefix: (json['prefix'] ?? '').toString(),
      suffix: (json['suffix'] ?? '').toString(),
      parents: parentsRaw.map((e) => e.toString()).toList(),
      permissionCount: (json['permissionCount'] is num)
          ? (json['permissionCount'] as num).toInt()
          : permsRaw.length,
      permissions: permsRaw
          .whereType<Map>()
          .map((e) => LpPermissionNode.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class LpInheritedGroup {
  final String group;
  final bool temporary;
  final int expiryEpochSec;

  const LpInheritedGroup({
    required this.group,
    required this.temporary,
    required this.expiryEpochSec,
  });

  factory LpInheritedGroup.fromJson(Map<String, dynamic> json) {
    return LpInheritedGroup(
      group: (json['group'] ?? '').toString(),
      temporary: json['temporary'] == true,
      expiryEpochSec: (json['expiryEpochSec'] is num)
          ? (json['expiryEpochSec'] as num).toInt()
          : 0,
    );
  }
}

class LpUserDetails {
  final String uuid;
  final String username;
  final String primaryGroup;
  final String prefix;
  final String suffix;
  final List<LpInheritedGroup> groups;
  final List<LpPermissionNode> permissions;

  const LpUserDetails({
    required this.uuid,
    required this.username,
    required this.primaryGroup,
    required this.prefix,
    required this.suffix,
    required this.groups,
    required this.permissions,
  });

  factory LpUserDetails.fromJson(Map<String, dynamic> json) {
    final groupsRaw = json['groups'] as List? ?? const [];
    final permsRaw = json['permissions'] as List? ?? const [];
    return LpUserDetails(
      uuid: (json['uuid'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      primaryGroup: (json['primaryGroup'] ?? 'default').toString(),
      prefix: (json['prefix'] ?? '').toString(),
      suffix: (json['suffix'] ?? '').toString(),
      groups: groupsRaw
          .whereType<Map>()
          .map((e) => LpInheritedGroup.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      permissions: permsRaw
          .whereType<Map>()
          .map((e) => LpPermissionNode.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}
