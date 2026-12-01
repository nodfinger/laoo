import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'employee_schedule_models.dart';

class EmployeeScheduleRepository {
  EmployeeScheduleRepository(this.api);
  final JsonApiClient api;
  static const path = '/api/time/employee-schedules';
  Future<List<Map<String, dynamic>>> overrideHistory({
    required DateTime from,
    required DateTime to,
    int? departmentId,
    int? employeeId,
  }) async {
    final result =
        await api.get(
              '$path/override-history',
              query: {
                'from': scheduleDate(from),
                'to': scheduleDate(to),
                if (departmentId != null) 'departmentId': '$departmentId',
                if (employeeId != null) 'employeeId': '$employeeId',
              },
            )
            as List;
    return result
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<void> deleteAssignment(int id, String rowVersion) =>
      api.delete('$path/assignments/$id', query: {'rowVersion': rowVersion});
  Future<ScheduleActions> actions() async => ScheduleActions.fromJson(
    Map<String, dynamic>.from(await api.get('$path/actions') as Map),
  );
  Future<ScheduleLookups> lookups({
    int? departmentId,
    DateTime? workDate,
    bool dutyGroups = false,
  }) async => ScheduleLookups.fromJson(
    Map<String, dynamic>.from(
      await api.get(
            '$path/lookups',
            query: {
              if (workDate != null) 'workDate': scheduleDate(workDate),
              if (dutyGroups) 'dutyGroups': 'true',
              if (departmentId != null) 'departmentId': '$departmentId',
            },
          )
          as Map,
    ),
  );
  Future<EmployeeScheduleResult> list({
    String? search,
    int? departmentId,
    int? groupId,
    int page = 1,
    int pageSize = 30,
  }) async => EmployeeScheduleResult.fromJson(
    Map<String, dynamic>.from(
      await api.get(
            path,
            query: {
              'page': '$page',
              'pageSize': '$pageSize',
              if (search?.trim().isNotEmpty == true) 'search': search!.trim(),
              if (departmentId != null) 'departmentId': '$departmentId',
              if (groupId != null) 'groupId': '$groupId',
            },
          )
          as Map,
    ),
  );
  Future<void> assign({
    required int employeeId,
    required int groupId,
    required DateTime date,
    required String reason,
  }) => api.post(
    '$path/assignments',
    body: {
      'employeeId': employeeId,
      'workScheduleGroupId': groupId,
      'effectiveFrom': scheduleDate(date),
      'reason': reason,
    },
  );
  Future<void> rotate({
    required int groupId,
    required int patternId,
    required DateTime date,
    required String reason,
  }) => api.post(
    '$path/group-rotations',
    body: {
      'workScheduleGroupId': groupId,
      'rotationPatternId': patternId,
      'anchorDate': scheduleDate(date),
      'effectiveFrom': scheduleDate(date),
      'reason': reason,
    },
  );
  Future<void> override({
    required int employeeId,
    required DateTime date,
    required bool dayOff,
    int? shiftId,
    required String reason,
  }) => api.post(
    '$path/overrides',
    body: {
      'employeeId': employeeId,
      'workDate': scheduleDate(date),
      'isDayOff': dayOff,
      'shiftTemplateId': dayOff ? null : shiftId,
      'reason': reason,
    },
  );
}
