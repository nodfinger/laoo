import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_time/features/rotation_patterns/annual_calendar.dart';

void main() {
  test('daily shift values do not identify the original planning rule', () {
    final weekly = rotationSpans(
      year: 2027,
      anchor: DateTime.utc(2027),
      rule: CalendarRule.weekly,
    );
    final interval = rotationSpans(
      year: 2027,
      anchor: DateTime.utc(2027),
      rule: CalendarRule.interval,
      interval: 7,
    );
    List<int> expanded(List<RotationSpan> spans) => [
      for (final span in spans)
        for (var i = 0; i <= span.end.difference(span.start).inDays; i++) 1,
    ];
    expect(expanded(weekly).take(7), expanded(interval).take(7));
  });
  test('weekly phase follows the weekday across leap day', () {
    final rows = rotationSpans(
      year: 2028,
      anchor: DateTime.utc(2027),
      rule: CalendarRule.weekly,
    );
    expect(
      rows.length,
      366 +
          (7 - DateTime.utc(2028, 12, 31).weekday) % 7 -
          (8 - DateTime.utc(2028).weekday) % 7,
    );
    expect(
      rows.every((r) => r.start == r.end && r.phase == r.start.weekday - 1),
      isTrue,
    );
  });
  for (final n in [7, 15, 30]) {
    test('every $n days keeps its phase across New Year', () {
      final anchor = DateTime.utc(2026, 12, 30);
      final rows = rotationSpans(
        year: 2027,
        anchor: anchor,
        rule: CalendarRule.interval,
        interval: n,
      );
      final remainder = DateTime.utc(2027).difference(anchor).inDays % n;
      expect(
        rows.first.start,
        DateTime.utc(
          2027,
        ).add(Duration(days: remainder == 0 ? 0 : n - remainder)),
      );
      expect(rows.last.start.year, 2027);
      var d = rows.first.start;
      for (final row in rows) {
        expect(row.start, d);
        while (!d.isAfter(row.end)) {
          expect(row.phase, d.difference(anchor).inDays ~/ n);
          d = d.add(const Duration(days: 1));
        }
      }
    });
  }
  test('monthly 5–20 and 21–4 continue over February and New Year', () {
    final rows = rotationSpans(
      year: 2028,
      anchor: DateTime.utc(2027),
      rule: CalendarRule.monthly,
      monthlyStarts: [21, 5],
    );
    expect(rows.first.start, DateTime.utc(2028, 1, 5));
    expect(rows.first.end, DateTime.utc(2028, 1, 20));
    expect(rows.last.end, DateTime.utc(2029, 1, 4));
  });
  test(
    '15 day period belongs to its start year and next year begins after it',
    () {
      final first = rotationSpans(
        year: 2026,
        anchor: DateTime.utc(2026, 12, 1),
        rule: CalendarRule.interval,
        interval: 15,
      );
      final next = rotationSpans(
        year: 2027,
        anchor: DateTime.utc(2026, 12, 1),
        rule: CalendarRule.interval,
        interval: 15,
      );
      expect(first.last.start, DateTime.utc(2026, 12, 31));
      expect(first.last.end, DateTime.utc(2027, 1, 14));
      expect(next.first.start, DateTime.utc(2027, 1, 15));
    },
  );
}
