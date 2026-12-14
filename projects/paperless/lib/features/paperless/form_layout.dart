import 'dart:math';

typedef FormNode = Map<String, dynamic>;

const fieldTypes = <String, String>{
  'heading': 'หัวข้อ',
  'note': 'ข้อความแนะนำ',
  'text': 'ข้อความสั้น',
  'textarea': 'ข้อความยาว',
  'number': 'ตัวเลข',
  'sum': 'ยอดรวม',
  'boundedNumber': 'ตัวเลขแบบช่วง',
  'date': 'วันที่',
  'time': 'เวลา',
  'checklist': 'Checklist (เลือกหลายค่า)',
  'select': 'รายการให้เลือก',
  'checkbox': 'ช่องติ๊ก',
  'file': 'ไฟล์แนบ',
  'tabs': 'ชุดแท็บ',
};

List<FormNode> children(FormNode node, String key) =>
    (node[key] as List).cast<FormNode>();

Iterable<FormNode> layoutRows(FormNode layout) =>
    children(layout, 'cards').expand((card) => children(card, 'rows'));

FormNode? containingLayout(FormNode layout, FormNode field) {
  for (final row in layoutRows(layout)) {
    for (final item in children(row, 'fields')) {
      if (identical(item, field)) return layout;
      if (item['type'] == 'tabs') {
        for (final tab in children(item, 'tabs')) {
          final found = containingLayout(tab, field);
          if (found != null) return found;
        }
      }
    }
  }
  return null;
}

bool containsRow(FormNode layout, FormNode destination) {
  for (final row in layoutRows(layout)) {
    if (identical(row, destination)) return true;
    for (final field in children(row, 'fields')) {
      if (field['type'] == 'tabs' &&
          children(field, 'tabs').any((tab) => containsRow(tab, destination))) {
        return true;
      }
    }
  }
  return false;
}

FormNode newRow([int columns = 1]) => {
  'columns': columns,
  'fields': <FormNode>[],
};
FormNode newCard(String name) => {
  'name': name,
  'rows': [newRow()],
};
FormNode emptyLayout() => {
  'cards': [newCard('ข้อมูลทั่วไป')],
};
String newFieldId() => List.generate(
  16,
  (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
FormNode newField(String type) => {
  'id': newFieldId(),
  'type': type,
  'name': fieldTypes[type],
  'required': false,
  if (type == 'sum') 'sources': <String>[],
  if (type == 'checklist') ...{
    'visibleRows': 5,
    'source': {'mode': 'lookup', 'dataset': 'items', 'column': 'itemName'},
  },
  if (type == 'select') 'options': ['ตัวเลือก 1', 'ตัวเลือก 2'],
  if (type == 'tabs')
    'tabs': [
      {'name': 'แท็บ 1', ...emptyLayout()},
    ],
};
void fitColumns(FormNode card, FormNode row, int cols) {
  row['columns'] = cols;
  final fields = children(row, 'fields');
  final rows = children(card, 'rows');
  var index = rows.indexOf(row) + 1;
  while (fields.length > cols) {
    final end = min(cols * 2, fields.length);
    final extra = fields.sublist(cols, end);
    fields.removeRange(cols, end);
    rows.insert(index++, {'columns': cols, 'fields': extra});
  }
}
