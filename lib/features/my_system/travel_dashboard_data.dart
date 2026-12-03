/// Calculations for rows already restricted by the dashboard API.
class TravelDashboardRow {
  const TravelDashboardRow({
    required this.id,
    required this.number,
    required this.startDate,
    required this.division,
    required this.department,
    required this.employee,
    required this.vehicle,
    required this.route,
    required this.flatFare,
    required this.total,
    this.status = 'APPROVED',
    this.claimDate,
    this.endDate,
    this.purpose = '',
    this.workPlace = '',
    this.startTime = '',
    this.endTime = '',
  });

  final int id;
  final String number, division, department, employee, vehicle, route;
  final DateTime startDate;
  final DateTime? endDate;
  final DateTime? claimDate;
  final bool flatFare;
  final String status;
  final String purpose;
  final String workPlace, startTime, endTime;
  final double total;

  factory TravelDashboardRow.fromJson(Map<String, dynamic> json) {
    final name = (json['employee'] ?? '').toString().trim();
    final nickname = (json['nickname'] ?? '').toString().trim();
    return TravelDashboardRow(
      id: (json['id'] as num).toInt(),
      number: (json['number'] ?? '').toString(),
      startDate: DateTime.parse(json['startDate'].toString()),
      endDate: DateTime.tryParse('${json['endDate'] ?? ''}'),
      division: (json['division'] ?? '').toString(),
      department: (json['department'] ?? '').toString(),
      employee: nickname.isEmpty ? name : '$name ($nickname)',
      vehicle: (json['vehicle'] ?? '').toString(),
      route: '${json['origin'] ?? ''} – ${json['destination'] ?? ''}',
      flatFare: json['flatFare'] == true,
      total: (json['total'] as num?)?.toDouble() ?? 0,
      status: (json['status'] ?? 'DRAFT').toString(),
      claimDate: DateTime.tryParse('${json['claimDate'] ?? ''}'),
      purpose: (json['purpose'] ?? '').toString(),
      workPlace: (json['workPlace'] ?? '').toString(),
      startTime: (json['startTime'] ?? '').toString(),
      endTime: (json['endTime'] ?? '').toString(),
    );
  }
}

class TravelDashboardFilter {
  const TravelDashboardFilter({
    this.divisions = const {},
    this.departments = const {},
    this.employees = const {},
    this.vehicles = const {},
    this.routes = const {},
    this.types = const {},
    this.from,
    this.to,
  });

  final Set<String> divisions, departments, employees, vehicles, routes, types;
  final DateTime? from, to;

  bool matches(TravelDashboardRow row) {
    bool contains(Set<String> filter, String value) =>
        filter.isEmpty || filter.contains(value);
    final day = DateTime(
      row.startDate.year,
      row.startDate.month,
      row.startDate.day,
    );
    final end = row.endDate ?? row.startDate;
    final lastDay = DateTime(end.year, end.month, end.day);
    return contains(divisions, row.division) &&
        contains(departments, row.department) &&
        contains(employees, row.employee) &&
        contains(vehicles, row.vehicle) &&
        contains(routes, row.route) &&
        contains(types, row.flatFare ? 'เหมาจ่าย' : 'ตามระยะทาง') &&
        (from == null ||
            !lastDay.isBefore(DateTime(from!.year, from!.month, from!.day))) &&
        (to == null || !day.isAfter(DateTime(to!.year, to!.month, to!.day)));
  }
}

List<MapEntry<String, double>> rankTravelAmounts(
  Iterable<TravelDashboardRow> rows,
  String Function(TravelDashboardRow) select,
  int limit,
) {
  final totals = <String, double>{};
  for (final row in rows) {
    final key = select(row).trim();
    if (key.isEmpty) continue;
    totals.update(key, (value) => value + row.total, ifAbsent: () => row.total);
  }
  final ranked = totals.entries.toList()
    ..sort((a, b) {
      final order = b.value.compareTo(a.value);
      return order != 0 ? order : a.key.compareTo(b.key);
    });
  return ranked.take(limit < 0 ? 0 : limit).toList();
}
