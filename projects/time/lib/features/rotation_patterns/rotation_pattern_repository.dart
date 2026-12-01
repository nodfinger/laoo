import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'rotation_pattern_models.dart';

class RotationPatternRepository {
  RotationPatternRepository(this.api);
  final JsonApiClient api;
  static const path = '/api/time/rotation-patterns';
  Future<RotationActions> actions() async => RotationActions.fromJson(
    Map<String, dynamic>.from(await api.get('$path/actions') as Map),
  );
  Future<List<ShiftOption>> shifts() async =>
      (await api.get('$path/shift-options') as List)
          .whereType<Map>()
          .map((x) => ShiftOption.fromJson(Map<String, dynamic>.from(x)))
          .toList();
  Future<RotationResult> list({
    int page = 1,
    int pageSize = 30,
    String? search,
    bool? active,
    String? ruleCode,
    int? year,
  }) async => RotationResult.fromJson(
    Map<String, dynamic>.from(
      await api.get(
            path,
            query: {
              'page': '$page',
              'pageSize': '$pageSize',
              if (search != null && search.trim().isNotEmpty)
                'search': search.trim(),
              if (active != null) 'isActive': '$active',
              if (ruleCode != null) 'ruleCode': ruleCode,
              if (year != null) 'year': '$year',
            },
          )
          as Map,
    ),
  );
  Future<RotationPattern> get(int id) async => RotationPattern.fromJson(
    Map<String, dynamic>.from(await api.get('$path/$id') as Map),
  );
  Future<void> rename(RotationPattern item, String name) => api.put('$path/${item.id}/name', body: {'name': name, 'rowVersion': item.rowVersion});
  Future<List<Map<String, dynamic>>> annualYears(int id) async =>
      (await api.get('$path/$id/annual-years') as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
  Future<void> save(RotationPattern x) async {
    x.id == null
        ? await api.post(path, body: x.toJson())
        : await api.put('$path/${x.id}', body: x.toJson());
  }

  Future<void> delete(RotationPattern x) =>
      api.delete('$path/${x.id}', query: {'rowVersion': x.rowVersion ?? ''});

  Future<int> deleteAnnualBatch(RotationPattern x, {int? year}) async {
    final result = await api.delete(
      '$path/${x.id}/annual-batch',
      query: {if (year != null) 'year': '$year'},
    );
    return (result as Map)['deleted'] as int;
  }
}
