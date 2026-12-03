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
    int page = 1,
    int pageSize = 30,
  }) async => Map<String, dynamic>.from(
    await api.get(
          path,
          query: {
            'fromWorkDate': _date(fromWorkDate),
            'toWorkDate': _date(toWorkDate),
            if (employeeIds.isNotEmpty) 'employeeIds': employeeIds.join(','),
            if (divisionIds.isNotEmpty) 'divisionIds': divisionIds.join(','),
            if (departmentIds.isNotEmpty)
              'departmentIds': departmentIds.join(','),
            if (groupIds.isNotEmpty) 'groupIds': groupIds.join(','),
            if (patternIds.isNotEmpty) 'patternIds': patternIds.join(','),
            if (periodRanges != null) 'periodRanges': periodRanges,
            'page': '$page',
            'pageSize': '$pageSize',
            if (employee?.trim().isNotEmpty == true)
              'employee': employee!.trim(),
            if (statusCode?.trim().isNotEmpty == true)
              'statusCode': statusCode!.trim(),
          },
        )
        as Map,
  );

  static String _date(DateTime value) =>
      '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}
