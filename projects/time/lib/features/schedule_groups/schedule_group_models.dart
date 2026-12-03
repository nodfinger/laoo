class ScheduleGroupActions {
  const ScheduleGroupActions({
    required this.caption,
    required this.screenType,
    required this.view,
    required this.create,
    required this.edit,
    required this.delete,
  });
  final String caption;
  final int screenType;
  final bool view, create, edit, delete;
  factory ScheduleGroupActions.fromJson(Map<String, dynamic> j) =>
      ScheduleGroupActions(
        caption: j['caption']?.toString() ?? 'กลุ่มตารางทำงาน',
        screenType: (j['screenType'] as num?)?.toInt() ?? 0,
        view: j['view'] == true,
        create: j['create'] == true,
        edit: j['edit'] == true,
        delete: j['delete'] == true,
      );
}

class ScheduleGroup {
  ScheduleGroup({
    this.id,
    required this.code,
    required this.name,
    this.description = '',
    this.active = true,
    this.isOnDuty = false,
    this.isFixedWeekly = false,
    this.members = 0,
    this.rotationName,
    this.rotationFrom,
    this.initialShift,
    this.rowVersion,
  });
  int? id;
  String code, name, description;
  bool active;
  bool isOnDuty;
  bool isFixedWeekly;
  int members;
  final String? rotationName, initialShift;
  final DateTime? rotationFrom;
  String? rowVersion;
  factory ScheduleGroup.fromJson(Map<String, dynamic> j) => ScheduleGroup(
    id: (j['workScheduleGroupId'] as num).toInt(),
    code: j['groupCode'].toString(),
    name: j['groupName'].toString(),
    description: j['descriptionText']?.toString() ?? '',
    active: j['isActive'] == true,
    isOnDuty: j['isOnDuty'] == true,
    isFixedWeekly: j['isFixedWeekly'] == true,
    rotationName: j['rotationName'] as String?,
    initialShift: j['initialShift'] as String?,
    rotationFrom: DateTime.tryParse(j['rotationFrom']?.toString() ?? ''),
    members: (j['memberCount'] as num?)?.toInt() ?? 0,
    rowVersion: j['rowVersion']?.toString(),
  );
  Map<String, dynamic> toJson() => {
    'groupCode': code,
    'groupName': name,
    'descriptionText': description,
    'isActive': active,
    'isOnDuty': isOnDuty,
    'isFixedWeekly': isFixedWeekly,
    'rowVersion': rowVersion,
  };
}

class ScheduleGroupResult {
  const ScheduleGroupResult({
    required this.total,
    required this.page,
    required this.pageSize,
    required this.items,
  });
  final int total, page, pageSize;
  final List<ScheduleGroup> items;
  factory ScheduleGroupResult.fromJson(Map<String, dynamic> j) =>
      ScheduleGroupResult(
        total: (j['total'] as num?)?.toInt() ?? 0,
        page: (j['page'] as num?)?.toInt() ?? 1,
        pageSize: (j['pageSize'] as num?)?.toInt() ?? 30,
        items: (j['items'] as List? ?? const [])
            .whereType<Map>()
            .map((x) => ScheduleGroup.fromJson(Map<String, dynamic>.from(x)))
            .toList(),
      );
}

class ScheduleGroupMemberOption {
  ScheduleGroupMemberOption.fromJson(Map<String, dynamic> j)
    : id = (j['employeeId'] as num).toInt(),
      code = j['employeeCode']?.toString() ?? '',
      name = j['fullName']?.toString() ?? '',
      nick = j['nickName']?.toString() ?? '',
      divisionId = (j['divisionId'] as num?)?.toInt(),
      divisionName = j['divisionName']?.toString() ?? '',
      departmentId = (j['departmentId'] as num?)?.toInt(),
      departmentName = j['departmentName']?.toString() ?? '',
      currentGroupId = (j['currentGroupId'] as num?)?.toInt();
  final int id;
  final String code, name, nick, divisionName, departmentName;
  final int? divisionId, departmentId, currentGroupId;
  String get display => nick.isEmpty ? name : '$name ($nick)';
}

class ScheduleGroupMemberLookup {
  ScheduleGroupMemberLookup.fromJson(Map<String, dynamic> j)
    : divisions = _pairs(j['divisions']),
      departments = _pairs(j['departments']),
      groups = _pairs(j['groups']),
      employees = (j['employees'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (x) => ScheduleGroupMemberOption.fromJson(
              Map<String, dynamic>.from(x),
            ),
          )
          .toList();
  final List<MapEntry<int, String>> divisions, departments, groups;
  final List<ScheduleGroupMemberOption> employees;
  static List<MapEntry<int, String>> _pairs(Object? x) =>
      (x as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) =>
                MapEntry((e['id'] as num).toInt(), e['name']?.toString() ?? ''),
          )
          .toList();
}
