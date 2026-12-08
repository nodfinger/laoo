import 'package:laoo_shared_core/laoo_shared_core.dart';

class AttendanceEventsRepository {
  AttendanceEventsRepository(this.api);

  final JsonApiClient api;
  static const path = '/api/time/attendance/events';

  Future<Map<String, dynamic>> actions() async =>
      Map<String, dynamic>.from(await api.get('$path/actions') as Map);

  Future<Map<String, dynamic>> list({
    required DateTime fromDateTime,
    required DateTime toDateTime,
    String? employee,
    String? deviceCode,
    String? sourceCode,
    Set<int> employeeIds = const {},
    Set<int> divisionIds = const {},
    Set<int> departmentIds = const {},
    Set<int> groupIds = const {},
    Set<int> patternIds = const {},
    String? periodRanges,
    String view = 'detail',
    String? sort,
    int page = 1,
    int pageSize = 30,
  }) => fetch(
    query(
      fromDateTime: fromDateTime,
      toDateTime: toDateTime,
      employee: employee,
      deviceCode: deviceCode,
      sourceCode: sourceCode,
      employeeIds: employeeIds,
      divisionIds: divisionIds,
      departmentIds: departmentIds,
      groupIds: groupIds,
      patternIds: patternIds,
      periodRanges: periodRanges,
      view: view,
      sort: sort,
      page: page,
      pageSize: pageSize,
    ),
  );

  Future<Map<String, dynamic>> fetch(Map<String, String> query) async =>
      Map<String, dynamic>.from(await api.get(path, query: query) as Map);

  Map<String, String> query({
    required DateTime fromDateTime,
    required DateTime toDateTime,
    String? employee,
    String? deviceCode,
    String? sourceCode,
    Set<int> employeeIds = const {},
    Set<int> divisionIds = const {},
    Set<int> departmentIds = const {},
    Set<int> groupIds = const {},
    Set<int> patternIds = const {},
    String? periodRanges,
    String view = 'detail',
    String? sort,
    int page = 1,
    int pageSize = 30,
  }) => {
    'fromDateTime': fromDateTime.toIso8601String(),
    'toDateTime': toDateTime.toIso8601String(),
    'view': view,
    if (sort != null && sort.isNotEmpty) 'sort': sort,
    'page': '$page',
    'pageSize': '$pageSize',
    if (employee?.trim().isNotEmpty == true) 'employee': employee!.trim(),
    if (deviceCode?.trim().isNotEmpty == true) 'deviceCode': deviceCode!.trim(),
    if (sourceCode?.trim().isNotEmpty == true) 'sourceCode': sourceCode!.trim(),
    if (employeeIds.isNotEmpty) 'employeeIds': employeeIds.join(','),
    if (divisionIds.isNotEmpty) 'divisionIds': divisionIds.join(','),
    if (departmentIds.isNotEmpty) 'departmentIds': departmentIds.join(','),
    if (groupIds.isNotEmpty) 'groupIds': groupIds.join(','),
    if (patternIds.isNotEmpty) 'patternIds': patternIds.join(','),
    if (periodRanges != null) 'periodRanges': periodRanges,
  };
}
