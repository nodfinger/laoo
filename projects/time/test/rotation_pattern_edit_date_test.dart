import 'package:flutter_test/flutter_test.dart';
import 'package:laoo_time/features/rotation_patterns/rotation_pattern_models.dart';

void main() {
  test('opening a saved pattern preserves its historical effective date', () {
    final pattern = RotationPattern.fromJson({
      'rotationPatternId': 1,
      'patternCode': 'EXAMPLE',
      'patternName': 'Example',
      'isActive': true,
      'effectiveFrom': '2020-01-02',
      'cycleDays': 1,
      'days': [
        {'dayNo': 1, 'isDayOff': false, 'shiftTemplateId': 5},
      ],
      'rowVersion': '0000000000000001',
      'ruleCode': 'WEEKLY',
      'ruleAnchor': '2019-12-30',
    });
    expect(pattern.effectiveFrom, DateTime(2020, 1, 2));
    expect(pattern.days.single.shiftId, 5);
    expect(pattern.ruleName, 'ประจำสัปดาห์');
    expect(pattern.ruleAnchor, DateTime(2019, 12, 30));
    expect(pattern.toJson()['ruleCode'], 'WEEKLY');
    expect(pattern.toJson()['ruleAnchor'], '2019-12-30');
  });
}
