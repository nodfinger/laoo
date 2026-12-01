import 'package:flutter_test/flutter_test.dart';
import 'package:laoo/features/assistant/assistant_list_options.dart';

void main() {
  test('extracts numbered and bullet lists without the marker', () {
    final result = assistantListOptions('เลือก\n1. ข่าว\n2. วันหยุด');
    expect(result.text, 'เลือก');
    expect(result.options, ['ข่าว', 'วันหยุด']);
    expect(assistantListOptions('เลือก\n- หนึ่ง\n- สอง').options, ['หนึ่ง', 'สอง']);
  });

  test('extracts result rows and leaves ordinary text unchanged', () {
    final result = assistantListOptions('รายการ\nA • หนึ่ง\nB • สอง');
    expect(result.options, ['A • หนึ่ง', 'B • สอง']);
    expect(result.text, 'รายการ');
    expect(assistantListOptions('รายการ\nA • หนึ่ง').options, ['A • หนึ่ง']);
    expect(assistantListOptions('ราคา 2.50 บาท\nข้อมูลทั่วไป').options, isEmpty);
  });
}
