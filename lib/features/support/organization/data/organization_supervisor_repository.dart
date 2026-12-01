import '../../../../core/api/api_client.dart';

class OrganizationSupervisorRepository {
  OrganizationSupervisorRepository({ApiClient? api})
    : _api = api ?? ApiClient();
  final ApiClient _api;

  Future<Map<String, dynamic>> candidates(int orgUnitId) async =>
      Map<String, dynamic>.from(await _api.get(
        '/api/company/organization-supervisors/$orgUnitId/candidates',
      ) as Map);

  Future<List<Map<String,dynamic>>> seniorEmployees() async => List<Map<String,dynamic>>.from(await _api.get('/api/company/organization-supervisors/senior-tree') as List);
  Future<void> saveManagerSupervisor(int division,int manager,int parent) => _api.put('/api/company/organization-supervisors/senior-tree/$manager?divisionId=$division',body:{'supervisorEmployeeId':parent});

  Future<List<Map<String, dynamic>>> list() async =>
      List<Map<String, dynamic>>.from(
        await _api.get('/api/company/organization-supervisors') as List,
      );

  Future<void> save(int orgUnitId, int employeeId, String supervisorType) =>
      _api.put(
        '/api/company/organization-supervisors/$orgUnitId',
        body: {'employeeId': employeeId, 'supervisorType': supervisorType},
      );
}
