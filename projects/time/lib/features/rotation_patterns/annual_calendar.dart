enum CalendarRule { weekly, interval, monthly }

class RotationSpan {
  const RotationSpan(this.start, this.end, this.phase);
  final DateTime start, end;
  final int phase;
}

DateTime calendarDay(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Boundaries are inclusive. The anchor survives a change of planning year.
List<RotationSpan> rotationSpans({
  required int year,
  required DateTime anchor,
  required CalendarRule rule,
  int interval = 7,
  List<int> monthlyStarts = const [5, 21],
}) {
  anchor = calendarDay(anchor);
  if (interval < 1 ||
      interval > 366 ||
      monthlyStarts.isEmpty ||
      monthlyStarts.any((n) => n < 1 || n > 28) ||
      monthlyStarts.toSet().length != monthlyStarts.length) {
    throw ArgumentError('รอบหรือวันเริ่มไม่ถูกต้อง');
  }
  final boundaries = [...monthlyStarts]..sort();
  final first = DateTime.utc(year);
  var day = anchor.isAfter(first) ? anchor : first;
  if (day == first && anchor.isBefore(first)) {
    switch (rule) {
      case CalendarRule.weekly:
        if (day.weekday != DateTime.monday) {
          day = day.add(Duration(days: 8 - day.weekday));
        }
      case CalendarRule.interval:
        final remainder = day.difference(anchor).inDays % interval;
        if (remainder != 0) day = day.add(Duration(days: interval - remainder));
      case CalendarRule.monthly:
        if (!boundaries.contains(day.day)) {
          day = DateTime.utc(year, 1, boundaries.first);
        }
    }
  }
  final spans = <RotationSpan>[];
  while (day.year == year) {
    late int phase;
    late DateTime next;
    switch (rule) {
      case CalendarRule.weekly:
        phase = day.weekday - 1;
        next = day.add(const Duration(days: 1));
      case CalendarRule.interval:
        phase = day.difference(anchor).inDays ~/ interval;
        next = anchor.add(Duration(days: (phase + 1) * interval));
      case CalendarRule.monthly:
        final index = boundaries.lastIndexWhere((n) => n <= day.day);
        phase = index < 0 ? boundaries.length - 1 : index;
        next = index == boundaries.length - 1
            ? DateTime.utc(year, day.month + 1, boundaries.first)
            : DateTime.utc(year, day.month, boundaries[index + 1]);
    }
    spans.add(RotationSpan(day, next.subtract(const Duration(days: 1)), phase));
    day = next;
  }
  if (rule == CalendarRule.weekly && spans.isNotEmpty) {
    while (day.weekday != DateTime.monday) {
      spans.add(RotationSpan(day, day, day.weekday - 1));
      day = day.add(const Duration(days: 1));
    }
  }
  return spans;
}
