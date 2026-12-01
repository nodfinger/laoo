import 'package:flutter_test/flutter_test.dart';
import 'package:laoo/features/my_system/travel_dashboard_data.dart';

void main() {
  TravelDashboardRow row(String name, String division, double total, int day) =>
      TravelDashboardRow(
        id: day,
        number: 'D$day',
        startDate: DateTime(2026, 11, day),
        division: division,
        department: 'IT',
        employee: name,
        vehicle: 'รถยนต์',
        route: 'A – B',
        flatFare: true,
        total: total,
      );
  final rows = [
    row('A', 'ฝ่าย 1', 100, 1),
    row('A', 'ฝ่าย 2', 200, 2),
    row('B', 'ฝ่าย 2', 500, 3),
  ];

  test('filters multiple divisions and inclusive dates together', () {
    final filter = TravelDashboardFilter(
      divisions: {'ฝ่าย 1', 'ฝ่าย 2'},
      employees: {'A'},
      from: DateTime(2026, 11, 2),
      to: DateTime(2026, 11, 2),
    );
    expect(rows.where(filter.matches).map((e) => e.total), [200]);
  });

  test('aggregates and ranks by amount before applying the limit', () {
    final result = rankTravelAmounts(rows, (row) => row.employee, 1);
    expect(result.single.key, 'B');
    expect(result.single.value, 500);
  });
}
