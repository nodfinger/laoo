import 'package:flutter/foundation.dart';

/// Notifies open screens after the current user saves or resets settings.
final listDisplayPreferencesRevision = ValueNotifier<int>(0);

/// A screen's explicitly approved, user-configurable display field.
class ListDisplayField {
  const ListDisplayField({
    required this.key,
    required this.label,
    this.defaultVisible = true,
    this.requiredVisible = false,
  });

  final String key;
  final String label;
  final bool defaultVisible;
  final bool requiredVisible;
}

/// Fields that are safe to display on the AI capability registry screen.
const aiCapabilityDisplayFields = <ListDisplayField>[
  ListDisplayField(key: 'system', label: 'ระบบ'),
  ListDisplayField(key: 'menu', label: 'เมนู'),
  ListDisplayField(key: 'name', label: 'ชื่อ', requiredVisible: true),
  ListDisplayField(key: 'description', label: 'คำอธิบาย'),
  ListDisplayField(key: 'approvedBy', label: 'ผู้อนุมัติ'),
  ListDisplayField(key: 'approvedAt', label: 'วันที่-เวลาอนุมัติ'),
  ListDisplayField(key: 'status', label: 'สถานะ'),
];

/// Displayable master data fields; generated codes are intentionally hidden.
const masterDataDisplayFields = <ListDisplayField>[
  ListDisplayField(key: 'name', label: 'ชื่อ', requiredVisible: true),
  ListDisplayField(key: 'sequence', label: 'เรียงลำดับแสดง'),
  ListDisplayField(key: 'shortCode', label: 'รหัสย่อ'),
];

const legalRequestDisplayFields = <ListDisplayField>[
  ListDisplayField(key:'number', label:'เลขที่เอกสาร', requiredVisible:true),
  ListDisplayField(key:'date', label:'วันที่ขอ'),
  ListDisplayField(key:'status', label:'สถานะ'),
];

const travelClaimDisplayFields = <ListDisplayField>[
  ListDisplayField(key: 'number', label: 'เลขที่เอกสาร', requiredVisible: true),
  ListDisplayField(key: 'status', label: 'สถานะ (แสดงก่อนเลขที่เอกสาร)'),
  ListDisplayField(key: 'date', label: 'วันที่ทำรายการ'),
  ListDisplayField(key: 'travelDates', label: 'วันที่เดินทาง'),
  ListDisplayField(key: 'department', label: 'แผนก'),
  ListDisplayField(key: 'division', label: 'ฝ่าย', defaultVisible: false),
  ListDisplayField(key: 'claimant', label: 'ชื่อผู้ทำรายการ'),
  ListDisplayField(key: 'submittedOnBehalf', label: 'ส่งอนุมัติแทน'),
  ListDisplayField(key: 'origin', label: 'ต้นทาง-ปลายทาง'),
  ListDisplayField(key: 'total', label: 'รวมเงินทั้งสิ้น'),
  ListDisplayField(key: 'purpose', label: 'วัตถุประสงค์'),
  ListDisplayField(key: 'workPlace', label: 'สถานที่ปฏิบัติงาน'),
  ListDisplayField(key: 'lastSavedAt', label: 'วันที่-เวลาบันทึกล่าสุด'),
  ListDisplayField(key: 'lastSavedBy', label: 'ผู้บันทึกล่าสุด'),
];

const gatePassDisplayFields = <ListDisplayField>[
  ListDisplayField(key: 'number', label: 'เลขที่เอกสาร', requiredVisible: true),
  ListDisplayField(key: 'documentDate', label: 'วันที่เอกสาร'),
  ListDisplayField(key: 'documentTime', label: 'เวลา'),
  ListDisplayField(key: 'exitDate', label: 'วันที่นำออก'),
  ListDisplayField(key: 'purpose', label: 'วัตถุประสงค์'),
  ListDisplayField(key: 'carrier', label: 'ผู้รับมอบ'),
  ListDisplayField(key: 'department', label: 'แผนกผู้ขอ'),
  ListDisplayField(key: 'requester', label: 'ชื่อผู้ขอ'),
  ListDisplayField(key: 'status', label: 'สถานะ'),
];

const intranetBirthdayCardFields = <ListDisplayField>[
  ListDisplayField(key: 'division', label: '\u0e1d\u0e48\u0e32\u0e22'),
  ListDisplayField(key: 'department', label: '\u0e41\u0e1c\u0e19\u0e01'),
  ListDisplayField(key: 'position', label: 'ตำแหน่งงาน'),
  ListDisplayField(
    key: 'code',
    label: '\u0e23\u0e2b\u0e31\u0e2a\u0e1e\u0e19\u0e31\u0e01\u0e07\u0e32\u0e19',
  ),
  ListDisplayField(
    key: 'month',
    label: '\u0e40\u0e14\u0e37\u0e2d\u0e19\u0e40\u0e01\u0e34\u0e14',
  ),
  ListDisplayField(
    key: 'name',
    label: '\u0e0a\u0e37\u0e48\u0e2d\u0e08\u0e23\u0e34\u0e07',
    requiredVisible: true,
  ),
  ListDisplayField(
    key: 'nickname',
    label: '\u0e0a\u0e37\u0e48\u0e2d\u0e40\u0e25\u0e48\u0e19',
  ),
];

const intranetWelcomeCardFields = <ListDisplayField>[
  ListDisplayField(key: 'division', label: 'ฝ่าย'),
  ListDisplayField(key: 'department', label: 'แผนก'),
  ListDisplayField(key: 'position', label: 'ตำแหน่งงาน'),
  ListDisplayField(key: 'code', label: 'รหัสพนักงาน'),
  ListDisplayField(key: 'startDate', label: 'วันที่เริ่มงาน'),
  ListDisplayField(key: 'name', label: 'ชื่อจริง', requiredVisible: true),
  ListDisplayField(key: 'nickname', label: 'ชื่อเล่น'),
];

const intranetContentDisplayFields = <ListDisplayField>[
  ListDisplayField(key: 'isDisplayed', label: 'แสดง'),
  ListDisplayField(key: 'status', label: 'สถานะ'),
  ListDisplayField(key: 'title', label: 'ชื่อเนื้อหา', requiredVisible: true),
  ListDisplayField(key: 'type', label: 'ประเภท'),
  ListDisplayField(key: 'body', label: 'รายละเอียด'),
  ListDisplayField(key: 'approver', label: 'ผู้อนุมัติ'),
  ListDisplayField(key: 'publishAt', label: 'วันที่เผยแพร่'),
  ListDisplayField(key: 'updatedByName', label: 'ชื่อผู้ทำรายการล่าสุด'),
  ListDisplayField(key: 'updatedAt', label: 'วันที่ทำรายการล่าสุด'),
];

const purchasingRequestDisplayFields = <ListDisplayField>[
  ListDisplayField(key: 'requestNo', label: 'เลขที่ขอ', requiredVisible: true),
  ListDisplayField(key: 'requestDate', label: 'วันที่ขอ'),
  ListDisplayField(key: 'divisionName', label: 'ฝ่าย'),
  ListDisplayField(key: 'departmentName', label: 'แผนก'),
  ListDisplayField(key: 'requesterName', label: 'ผู้ขอ'),
  ListDisplayField(key: 'status', label: 'สถานะ'),
  ListDisplayField(key: 'responsibleName', label: 'ผู้รับผิดชอบ'),
];

const availabilitySecurityDisplayFields = <ListDisplayField>[
  ListDisplayField(key: 'status', label: 'สถานะงาน'),
  ListDisplayField(key: 'group', label: 'กลุ่มงาน'),
  ListDisplayField(key: 'type', label: 'ประเภทงาน'),
  ListDisplayField(key: 'startAt', label: 'วันที่–เวลา เริ่มงาน'),
  ListDisplayField(key: 'endAt', label: 'วันที่–เวลา สิ้นสุด'),
  ListDisplayField(key: 'reporter', label: 'ชื่อผู้แจ้ง'),
  ListDisplayField(key: 'details', label: 'รายละเอียด'),
  ListDisplayField(key: 'note', label: 'หมายเหตุ'),
  ListDisplayField(key: 'closeNote', label: 'หมายเหตุปิดงาน'),
];

/// Preferences contain presentation keys only; authorization stays server-side.
class ListDisplayPreferences {
  const ListDisplayPreferences({
    this.order = const [],
    this.hidden = const {},
    this.actionOnRight = false,
  });

  final List<String> order;
  final Set<String> hidden;
  final bool actionOnRight;

  factory ListDisplayPreferences.fromJson(Map<String, dynamic> json) {
    Iterable<String> keys(Object? value) => value is List
        ? value.whereType<String>().where((key) => key.isNotEmpty)
        : const <String>[];
    return ListDisplayPreferences(
      order: keys(json['order']).toList(growable: false),
      hidden: keys(json['hidden']).toSet(),
      actionOnRight: json['actionOnRight'] == true,
    );
  }

  Map<String, Object> toJson() => {
    'order': order,
    'hidden': hidden.toList(growable: false),
    'actionOnRight': actionOnRight,
  };

  /// Keep existing choices while appending newly registered fields, and ignore
  /// stale or duplicate keys. Required fields can never be hidden.
  List<ListDisplayField> resolve(List<ListDisplayField> registered) {
    final fields = {for (final field in registered) field.key: field};
    final result = <ListDisplayField>[];
    final seen = <String>{};
    for (final key in [...order, ...registered.map((field) => field.key)]) {
      final field = fields[key];
      if (field != null && seen.add(key)) result.add(field);
    }
    if (identical(registered, travelClaimDisplayFields) && order.isNotEmpty) {
      var anchor = result.indexWhere((field) => field.key == 'date');
      for (final key in ['travelDates', 'department', 'claimant']) {
        final existing = result.indexWhere((field) => field.key == key);
        if (existing < 0) continue;
        if (!order.contains(key) && anchor >= 0) {
          final field = result.removeAt(existing);
          if (existing < anchor) anchor--;
          result.insert(++anchor, field);
        } else if (existing >= 0) {
          anchor = existing;
        }
      }
    }
    return result;
  }

  bool isVisible(ListDisplayField field) {
    if (field.requiredVisible) return true;
    if (hidden.contains(field.key)) return false;
    return order.contains(field.key) || field.defaultVisible;
  }
}
