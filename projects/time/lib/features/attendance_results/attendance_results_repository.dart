import 'package:laoo_shared_core/laoo_shared_core.dart';

class AttendanceResultsRepository {
  AttendanceResultsRepository(this.api);

  final JsonApiClient api;
  static const path = '/api/time/attendance/results';

  Future<Map<String, dynamic>> actions() async =>
      Map<String, dynamic>.from(await api.get('$path/actions') as Map);

  Future<Map<String, dynamic>> punches(int resultId) async =>
      Map<String, dynamic>.from(
        await api.get('$path/$resultId/punches') as Map,
      );

  Map<String, String> query({
    required DateTime fromWorkDate,
    required DateTime toWorkDate,
    String? employee,
    String? statusCode,
    Set<int> employeeIds = const {},
    Set<int> divisionIds = const {},
    Set<int> departmentIds = const {},
    Set<int> groupIds = const {},
    Set<int> patternIds = const {},
    String? periodRanges,
    Set<String> sessionIssues = const {},
    int page = 1,
    int pageSize = 30,
  }) => {
    'fromWorkDate': _date(fromWorkDate),
    'toWorkDate': _date(toWorkDate),
    if (employeeIds.isNotEmpty) 'employeeIds': employeeIds.join(','),
    if (divisionIds.isNotEmpty) 'divisionIds': divisionIds.join(','),
    if (departmentIds.isNotEmpty) 'departmentIds': departmentIds.join(','),
    if (groupIds.isNotEmpty) 'groupIds': groupIds.join(','),
    if (patternIds.isNotEmpty) 'patternIds': patternIds.join(','),
    if (periodRanges != null) 'periodRanges': periodRanges,
    if (sessionIssues.isNotEmpty) 'sessionIssues': sessionIssues.join(','),
    'page': '$page',
    'pageSize': '$pageSize',
    if (employee?.trim().isNotEmpty == true) 'employee': employee!.trim(),
    if (statusCode?.trim().isNotEmpty == true) 'statusCode': statusCode!.trim(),
  };
  Future<Map<String, dynamic>> fetch(Map<String, String> query) async =>
      Map<String, dynamic>.from(await api.get(path, query: query) as Map);

  Future<Map<String, dynamic>> list({
    required DateTime fromWorkDate,
    required DateTime toWorkDate,
    String? employee,
    String? statusCode,
    Set<int> employeeIds = const {},
    Set<int> divisionIds = const {},
    Set<int> departmentIds = const {},
    Set<int> groupIds = const {},
    Set<int> patternIds = const {},
    String? periodRanges,
    Set<String> sessionIssues = const {},
    int page = 1,
    int pageSize = 30,
  }) => fetch(
    query(
      fromWorkDate: fromWorkDate,
      toWorkDate: toWorkDate,
      employee: employee,
      statusCode: statusCode,
      employeeIds: employeeIds,
      divisionIds: divisionIds,
      departmentIds: departmentIds,
      groupIds: groupIds,
      patternIds: patternIds,
      periodRanges: periodRanges,
      sessionIssues: sessionIssues,
      page: page,
      pageSize: pageSize,
    ),
  );

  static String _date(DateTime value) =>
      '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}
