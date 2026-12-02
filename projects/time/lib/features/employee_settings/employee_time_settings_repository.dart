import 'package:laoo_shared_core/laoo_shared_core.dart';

import 'employee_time_settings_models.dart';

class EmployeeTimeSettingsRepository {
  EmployeeTimeSettingsRepository(this.api);

  static const path = '/api/time/employee-settings';
  final JsonApiClient api;

  Future<EmployeeTimeActions> actions() async {
    final json = await api.get('$path/actions');
    return EmployeeTimeActions.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<EmployeeTimeSettingsResult> list({
    String? search,
    bool? isActive,
    bool? requiresAttendance,
    int? divisionOrgUnitId,
    int? departmentOrgUnitId,
    String? activeValues,
    String? requirementValues,
    String? divisionValues,
    String? departmentValues,
    int page = 1,
    int pageSize = 30,
  }) async {
    final query = <String, String>{
      'page': '$page',
      'pageSize': '$pageSize',
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      if (isActive != null) 'isActive': '$isActive',
      if (requiresAttendance != null)
        'requirementCode': requiresAttendance ? 'REQUIRED' : 'EXEMPT',
      if (divisionOrgUnitId != null) 'divisionOrgUnitId': '$divisionOrgUnitId',
      if (departmentOrgUnitId != null)
        'departmentOrgUnitId': '$departmentOrgUnitId',
      if (activeValues != null) 'activeValues': activeValues,
      if (requirementValues != null) 'requirementValues': requirementValues,
      if (divisionValues != null) 'divisionValues': divisionValues,
      if (departmentValues != null) 'departmentValues': departmentValues,
    };
    final json = await api.get(path, query: query);
    return EmployeeTimeSettingsResult.fromJson(
      Map<String, dynamic>.from(json as Map),
    );
  }

  Future<EmployeeOrganizationFilterOptions> organizationFilters() async {
    final json = await api.get('$path/organization-filters');
    return EmployeeOrganizationFilterOptions.fromJson(
      Map<String, dynamic>.from(json as Map),
    );
  }

  Future<void> update(
    int employeeId,
    EmployeeTimeSettingsUpdate request,
  ) async {
    await api.put('$path/$employeeId', body: request.toJson());
  }

  Future<List<Map<String, dynamic>>> history(int employeeId) async {
    final data = Map<String, dynamic>.from(
      await api.get('$path/$employeeId/history') as Map,
    );
    return (data['items'] as List? ?? [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }
}
