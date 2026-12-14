import 'dart:convert';
import 'package:flutter/material.dart';
import 'form_layout.dart';
import 'choice_source.dart';

class LayoutEditor extends StatefulWidget {
  const LayoutEditor({
    super.key,
    required this.layout,
    required this.changed,
    this.preview = false,
    this.settings,
    this.loadChoices,
    this.allowed = ChoiceDataset.values,
    this.sourceColumns = const {},
    this.warn,
    this.answers,
  });
  final FormNode layout;
  final VoidCallback changed;
  final bool preview;
  final Widget? settings;
  final List<ChoiceDataset> allowed;
  final Map<String, List<String>> sourceColumns;
  final LoadChoices? loadChoices;
  final ValueChanged<String>? warn;
  final Map<String, dynamic>? answers;
  @override
  State<LayoutEditor> createState() => _LayoutEditorState();
}

class _LayoutEditorState extends State<LayoutEditor> {
  final activeTabs = Map<FormNode, int>.identity();
  final collapsedCards = Set<FormNode>.identity();
  final collapsedSections = <String>{};
  final history = <String>[];
  final rowHistory = Map<FormNode, List<String>>.identity();
  FormNode? target, selected;
  bool get edit => !widget.preview;
  Iterable<FormNode> allRows(FormNode layout) sync* {
    for (final row in layoutRows(layout)) {
      yield row;
      for (final field in children(row, 'fields')) {
        if (field['type'] == 'tabs') {
          for (final tab in children(field, 'tabs')) {
            yield* allRows(tab);
          }
        }
      }
    }
  }

  void change(VoidCallback fn) {
    final before = Map<FormNode, String>.identity();
    for (final row in allRows(widget.layout)) {
      before[row] = jsonEncode(row);
    }
    remember();
    setState(fn);
    for (final row in allRows(widget.layout)) {
      final previous = before[row];
      if (previous != null && previous != jsonEncode(row)) {
        final changes = rowHistory.putIfAbsent(row, () => []);
        changes.add(previous);
        if (changes.length > 50) changes.removeAt(0);
      }
    }
    widget.changed();
  }

  void undoRow(FormNode row) {
    final changes = rowHistory[row];
    if (changes == null || changes.isEmpty) return;
    final previous = jsonDecode(changes.last) as Map<String, dynamic>;
    final previousIds = children(
      previous,
      'fields',
    ).map((field) => field['id']).toSet();
    final usedElsewhere = allRows(widget.layout)
        .where((other) => !identical(other, row))
        .any(
          (other) => children(
            other,
            'fields',
          ).any((field) => previousIds.contains(field['id'])),
        );
    if (usedElsewhere) {
      widget.warn?.call(
        'ไม่สามารถย้อนกลับได้ เนื่องจากองค์ประกอบถูกย้ายไปแถวอื่น',
      );
      return;
    }
    changes.removeLast();
    setState(() {
      row
        ..clear()
        ..addAll(previous);
      selected = null;
      target = row;
      activeTabs.clear();
      history.clear();
      rowHistory.removeWhere((key, _) => !identical(key, row));
    });
    widget.changed();
  }

  void remember() {
    history.add(jsonEncode(widget.layout));
    if (history.length > 50) history.removeAt(0);
  }

  void undo() {
    if (history.isEmpty) return;
    final previous = jsonDecode(history.removeLast()) as Map<String, dynamic>;
    setState(() {
      widget.layout
        ..clear()
        ..addAll(previous);
      selected = null;
      target = null;
      activeTabs.clear();
      collapsedCards.clear();
      rowHistory.clear();
    });
    widget.changed();
  }

  Future<String?> ask(
    String title,
    String current, {
    bool allowEmpty = false,
  }) async {
    var value = current;
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: current,
          autofocus: true,
          maxLength: 200,
          onChanged: (v) => value = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () {
              if (allowEmpty || value.trim().isNotEmpty)
                Navigator.pop(ctx, value.trim());
            },
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
  }

  Future<void> rename(FormNode item, {bool allowEmpty = false}) async {
    final name = await ask('เปลี่ยนชื่อ', item['name'], allowEmpty: allowEmpty);
    if (name != null && mounted) change(() => item['name'] = name);
  }

  Future<void> remove(String name, VoidCallback fn) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('ยืนยันลบ$name'),
        content: Text('ลบ$nameและข้อมูลภายในจากแม่แบบร่างหรือไม่'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ปิด'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      change(() {
        fn();
        selected = null;
        target = null;
      });
    }
  }

  Widget tool(String name, VoidCallback fn) => TextButton(
    onPressed: fn,
    style: name == 'ลบแถว' || name == 'ลบแท็บ' || name == 'ลบการ์ด'
        ? TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          )
        : null,
    child: Text(name),
  );
  Future<void> addCard(FormNode parent) async {
    final name = await ask('เพิ่มการ์ด', 'ข้อมูล', allowEmpty: true);
    if (name != null && mounted) {
      final card = newCard(name);
      change(() {
        children(parent, 'cards').add(card);
        target = children(card, 'rows').first;
        selected = null;
      });
    }
  }

  Map<String, String> permittedColumns(ChoiceDataset dataset) => {
    for (final entry in dataset.columns.entries)
      if (widget.sourceColumns[dataset.name]?.contains(entry.key) == true)
        entry.key: entry.value,
  };

  String linkKey(ChoiceDataset dataset, String column) =>
      'link:${dataset.name}:$column';

  Map<String, String> get linkedTools {
    final saved = widget.layout['linkedColumns'] as List? ?? [];
    return {
      for (final dataset in widget.allowed)
        for (final column in permittedColumns(dataset).entries)
          if (saved.contains(linkKey(dataset, column.key)))
            linkKey(dataset, column.key):
                '${dataset.caption} · ${column.value}',
    };
  }

  Future<void> chooseLinks() async {
    final tables = widget.allowed
        .where((d) => permittedColumns(d).isNotEmpty)
        .toList();
    var active = tables.firstOrNull;
    var tableQuery = '', columnQuery = '';
    final choices = linkedTools.keys.toSet();
    final result = await showDialog<List<String>>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (ctx, refresh) {
          Widget pane(
            String title,
            String label,
            ValueChanged<String> search,
            List<Widget> rows, {
            Key? searchKey,
          }) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(title, style: Theme.of(ctx).textTheme.titleMedium),
              TextField(
                key: searchKey,
                decoration: InputDecoration(
                  labelText: label,
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: search,
              ),
              Expanded(
                child: rows.isEmpty
                    ? const Center(child: Text('ไม่พบรายการ'))
                    : ListView(children: rows),
              ),
            ],
          );
          final left = pane(
            'ตารางข้อมูล',
            'ค้นหาตาราง',
            (v) => refresh(() => tableQuery = v.trim().toLowerCase()),
            [
              for (final d in tables)
                if ('${d.caption} ${d.name} ${d.system}'.toLowerCase().contains(
                  tableQuery,
                ))
                  ListTile(
                    title: Text(d.caption),
                    subtitle: Text(d.system),
                    selected: d == active,
                    selectedTileColor: Theme.of(
                      ctx,
                    ).colorScheme.primaryContainer,
                    onTap: () => refresh(() {
                      active = d;
                      columnQuery = '';
                    }),
                  ),
            ],
          );
          final table = active;
          final right = pane(
            table == null ? 'คอลัมน์' : 'คอลัมน์ · ${table.caption}',
            'ค้นหาคอลัมน์',
            (v) => refresh(() => columnQuery = v.trim().toLowerCase()),
            [
              if (table != null)
                for (final e in permittedColumns(table).entries)
                  if ('${e.value} ${e.key}'.toLowerCase().contains(columnQuery))
                    CheckboxListTile(
                      title: Text(e.value),
                      subtitle: Text(e.key),
                      value: choices.contains(linkKey(table, e.key)),
                      onChanged: (v) => refresh(() {
                        final key = linkKey(table, e.key);
                        if (v == true) {
                          choices.add(key);
                        } else {
                          choices.remove(key);
                        }
                      }),
                    ),
            ],
            searchKey: ValueKey(table),
          );
          return AlertDialog(
            title: const Text('เชื่อมโยงข้อมูล'),
            content: SizedBox(
              width: 760,
              height: 420,
              child: LayoutBuilder(
                builder: (_, box) => box.maxWidth >= 480
                    ? Row(
                        spacing: 16,
                        children: [
                          Expanded(child: left),
                          Expanded(child: right),
                        ],
                      )
                    : Column(
                        spacing: 12,
                        children: [
                          Expanded(child: left),
                          Expanded(child: right),
                        ],
                      ),
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('ปิด'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, choices.toList()),
                child: const Text('ใช้กับฟอร์ม'),
              ),
            ],
          );
        },
      ),
    );
    if (result != null && mounted)
      change(() => widget.layout['linkedColumns'] = result);
  }

  void insert(FormNode card, FormNode row, String type, [int? index]) {
    final linked = type.startsWith('link:');
    if (linked && !linkedTools.containsKey(type)) return;
    final field = newField(linked ? 'select' : type);
    if (linked) {
      final parts = type.split(':');
      field['linkedColumn'] = type;
      field['displayOnly'] = true;
      field['name'] = linkedTools[type];
      field['source'] = {
        'mode': 'lookup',
        'dataset': parts[1],
        'column': parts[2],
      };
    }
    change(() {
      final fields = children(row, 'fields');
      fields.insert(index ?? fields.length, field);
      fitColumns(card, row, row['columns']);
      selected = field;
      target = children(
        card,
        'rows',
      ).firstWhere((r) => children(r, 'fields').contains(field));
    });
  }

  Future<void> pickType(FormNode c, FormNode r, int i) async {
    final links = linkedTools;
    final type = await showDialog<String>(
      context: context,
      builder: (ctx) {
        Widget group(String title, Map<String, String> options) => Card(
          margin: EdgeInsets.zero,
          child: ExpansionTile(
            title: Text(title),
            initiallyExpanded: true,
            children: [
              for (final option in options.entries)
                ListTile(
                  title: Text(option.value),
                  onTap: () => Navigator.pop(ctx, option.key),
                ),
            ],
          ),
        );
        return SimpleDialog(
          title: const Text('เพิ่มองค์ประกอบ'),
          contentPadding: const EdgeInsets.all(16),
          children: [
            if (links.isNotEmpty) ...[
              group('เชื่อมโยงข้อมูล', links),
              const SizedBox(height: 8),
            ],
            group('องค์ประกอบทั่วไป', fieldTypes),
          ],
        );
      },
    );
    if (type != null && mounted) insert(c, r, type, i);
  }

  Widget cards(FormNode parent) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final c in children(parent, 'cards'))
        DragTarget<({FormNode parent, FormNode card, FormNode row})>(
          onWillAcceptWithDetails: (details) =>
              edit &&
              identical(details.data.parent, parent) &&
              !identical(details.data.card, c),
          onAcceptWithDetails: (details) {
            final moving = details.data;
            change(() {
              children(moving.card, 'rows').remove(moving.row);
              children(c, 'rows').add(moving.row);
              collapsedCards.remove(c);
              target = moving.row;
            });
          },
          builder: (context, candidates, _) => Card(
            color: candidates.isEmpty
                ? Theme.of(context).colorScheme.surface
                : Theme.of(context).colorScheme.primaryContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (edit || (c['name'] as String).trim().isNotEmpty)
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() {
                              if (!collapsedCards.add(c))
                                collapsedCards.remove(c);
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child:
                                  (c['name'] as String).trim().isEmpty && edit
                                  ? Align(
                                      alignment: Alignment.centerLeft,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary
                                              .withValues(alpha: .1),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: const Text('ไม่กำหนดชื่อ'),
                                      ),
                                    )
                                  : Text(
                                      c['name'],
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: collapsedCards.contains(c)
                              ? 'ขยายการ์ด'
                              : 'ยุบการ์ด',
                          icon: Icon(
                            collapsedCards.contains(c)
                                ? Icons.expand_more
                                : Icons.expand_less,
                          ),
                          onPressed: () => setState(() {
                            if (!collapsedCards.add(c))
                              collapsedCards.remove(c);
                          }),
                        ),
                      ],
                    ),
                  if (edit)
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        tool('เปลี่ยนชื่อ', () => rename(c, allowEmpty: true)),
                        tool(
                          'ลบการ์ด',
                          () => remove(
                            'การ์ด',
                            () => children(parent, 'cards').remove(c),
                          ),
                        ),
                      ],
                    ),
                  if (!edit && (c['name'] as String).trim().isEmpty)
                    Stack(
                      children: [
                        if (!collapsedCards.contains(c))
                          Padding(
                            padding: const EdgeInsets.only(right: 48),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final r in children(c, 'rows'))
                                  rowView(parent, c, r),
                              ],
                            ),
                          )
                        else
                          const SizedBox(height: 40),
                        Positioned(
                          right: 0,
                          top: 0,
                          child: IconButton(
                            tooltip: collapsedCards.contains(c)
                                ? 'ขยายการ์ด'
                                : 'ยุบการ์ด',
                            icon: Icon(
                              collapsedCards.contains(c)
                                  ? Icons.expand_more
                                  : Icons.expand_less,
                            ),
                            onPressed: () => setState(() {
                              if (!collapsedCards.add(c))
                                collapsedCards.remove(c);
                            }),
                          ),
                        ),
                      ],
                    )
                  else
                    Offstage(
                      offstage: collapsedCards.contains(c),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final r in children(c, 'rows'))
                            rowView(parent, c, r),
                          if (edit)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: tool(
                                '+ เพิ่มแถว',
                                () => change(() {
                                  final row = newRow();
                                  children(c, 'rows').add(row);
                                  target = row;
                                  selected = null;
                                }),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      if (edit)
        Align(
          alignment: Alignment.centerLeft,
          child: tool('+ เพิ่มการ์ด', () => addCard(parent)),
        ),
    ],
  );
  Future<void> moveRow(FormNode parent, FormNode source, FormNode row) async {
    final destination = await showDialog<FormNode>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('ย้ายแถวไปยังการ์ด'),
        children: [
          for (final card in children(parent, 'cards'))
            if (!identical(card, source))
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, card),
                child: Text(
                  (card['name'] as String).trim().isEmpty
                      ? 'ไม่กำหนดชื่อ'
                      : card['name'],
                ),
              ),
        ],
      ),
    );
    if (destination == null || !mounted) return;
    change(() {
      children(source, 'rows').remove(row);
      children(destination, 'rows').add(row);
      collapsedCards.remove(destination);
      target = row;
    });
  }

  Widget rowView(FormNode parent, FormNode c, FormNode r) {
    final fields = children(r, 'fields'), cols = r['columns'] as int;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (edit)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              Draggable<({FormNode parent, FormNode card, FormNode row})>(
                data: (parent: parent, card: c, row: r),
                feedback: Material(
                  elevation: 4,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'ย้ายแถว ${children(c, 'rows').indexOf(r) + 1}',
                    ),
                  ),
                ),
                child: const Tooltip(
                  message: 'ลากแถวไปยังการ์ด',
                  child: Icon(Icons.drag_indicator),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'แถว ${children(c, 'rows').indexOf(r) + 1}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const Text('จำนวนช่อง'),
              if (children(parent, 'cards').length > 1)
                tool('ย้ายแถว', () => moveRow(parent, c, r)),
              for (var n = 1; n <= 4; n++)
                ChoiceChip(
                  label: Text('$n'),
                  selected: cols == n,
                  onSelected: (_) => change(() => fitColumns(c, r, n)),
                ),
              tool(
                'ลบแถว',
                () => remove('แถว', () => children(c, 'rows').remove(r)),
              ),
            ],
          ),
        LayoutBuilder(
          builder: (_, bounds) {
            final visible = edit
                ? cols
                : bounds.maxWidth < 460
                ? 1
                : bounds.maxWidth < 750 && cols > 2
                ? 2
                : cols;
            final width = (bounds.maxWidth - 8 * (visible - 1)) / visible;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (int i = 0; i < (edit ? cols : fields.length); i++)
                    SizedBox(
                      width: width,
                      child: slot(
                        c,
                        r,
                        i,
                        i < fields.length ? fields[i] : null,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        if (edit)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: rowHistory[r]?.isNotEmpty == true
                  ? () => undoRow(r)
                  : null,
              icon: const Icon(Icons.undo),
              label: const Text('ย้อนกลับ'),
            ),
          ),
      ],
    );
  }

  Widget slot(FormNode card, FormNode row, int index, FormNode? f) {
    if (!edit) return fieldView(f!);
    final tile = f == null
        ? OutlinedButton(
            onPressed: () =>
                pickType(card, row, children(row, 'fields').length),
            child: Text('＋ ช่อง ${index + 1}'),
          )
        : InkWell(
            onTap: () => setState(() {
              target = row;
              selected = f;
            }),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: identical(selected, f)
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).dividerColor,
                ),
              ),
              child: f['type'] == 'tabs'
                  ? fieldView(f)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (f['type'] == 'checklist') ...[
                          Draggable<Object>(
                            data: (row: row, field: f),
                            feedback: Material(child: Text(fieldCaption(f))),
                            child: const Tooltip(
                              message: 'ลากเพื่อย้ายช่อง',
                              child: Icon(Icons.drag_indicator),
                            ),
                          ),
                          Listener(
                            onPointerDown: (_) {
                              if (!identical(selected, f)) {
                                setState(() {
                                  target = row;
                                  selected = f;
                                });
                              }
                            },
                            child: fieldView(f),
                          ),
                        ] else ...[
                          Text(fieldCaption(f)),
                          Text(fieldTypes[f['type']] ?? ''),
                        ],
                      ],
                    ),
            ),
          );
    return DragTarget<Object>(
      onWillAcceptWithDetails: (d) {
        if (d.data is String) return true;
        if (d.data is! ({FormNode row, FormNode field})) return false;
        final item = d.data as ({FormNode row, FormNode field});
        // Moving a tab container into one of its own descendants would create a cycle.
        return !identical(item.field, f) &&
            (item.field['type'] != 'tabs' ||
                !children(
                  item.field,
                  'tabs',
                ).any((tab) => containsRow(tab, row)));
      },
      onAcceptWithDetails: (d) {
        if (d.data is String) {
          insert(
            card,
            row,
            d.data as String,
            index.clamp(0, children(row, 'fields').length),
          );
          return;
        }
        final item = d.data as ({FormNode row, FormNode field});
        change(() {
          children(item.row, 'fields').remove(item.field);
          final fields = children(row, 'fields');
          fields.insert(index.clamp(0, fields.length), item.field);
          fitColumns(card, row, row['columns']);
          selected = item.field;
          target = children(
            card,
            'rows',
          ).firstWhere((r) => children(r, 'fields').contains(item.field));
        });
      },
      builder: (_, __, ___) => f == null || f['type'] == 'checklist'
          ? tile
          : Draggable<Object>(
              data: (row: row, field: f),
              feedback: Material(child: Text(fieldCaption(f))),
              child: tile,
            ),
    );
  }

  String fieldCaption(FormNode field) => field['required'] == true
      ? '* ${field['name']}'
      : field['name'] as String;

  final checklistSelections = <String, Set<String>>{};
  final previewNumbers = <String, String>{};
  final numberControllers = <String, TextEditingController>{};

  @override
  void dispose() {
    for (final controller in numberControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  List<FormNode> numberFields(FormNode field) {
    final scope = containingLayout(widget.layout, field) ?? widget.layout;
    return [
      for (final row in layoutRows(scope))
        for (final f in children(row, 'fields'))
          if (['number', 'boundedNumber'].contains(f['type'])) f,
    ];
  }

  List<String> sources(FormNode f) => List<String>.from(f['sources'] ?? []);
  String result(FormNode f) {
    final fields = {for (final n in numberFields(f)) n['id']: n};
    final ids = sources(f);
    if (ids.isEmpty) return '—';
    double total = 0, term = 0;
    for (final id in ids) {
      final source = fields[id];
      if (source == null) return '—';
      final value = double.tryParse(
        previewNumbers[id] ?? source['default']?.toString() ?? '',
      );
      if (value == null || !value.isFinite) return '—';
      final op = id == ids.first ? '+' : (f['operators']?[id] ?? '+');
      if (op == '×') {
        term *= value;
      } else if (op == '÷') {
        if (value == 0) return 'หารด้วยศูนย์ไม่ได้';
        term /= value;
      } else {
        total += term;
        term = op == '−' ? -value : value;
      }
    }
    final value = total + term;
    if (!value.isFinite) return '—';
    return double.parse(
      value.toStringAsPrecision(15),
    ).toString().replaceFirst(RegExp(r'\.0$'), '');
  }

  Future<void> chooseSources(FormNode field) async {
    final available = {
      for (final f in numberFields(field))
        f['id'] as String: f['name'] as String,
    };
    final ids = sources(field).where(available.containsKey).toList();
    final ops = [
      for (final id in ids) (field['operators']?[id] ?? '+') as String,
    ];
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final rows = [
            ...ids,
            ...available.keys.where((id) => !ids.contains(id)),
          ];
          void move(int from, int to) => refresh(() {
            ids.insert(to, ids.removeAt(from));
          });
          return Dialog(
            child: SizedBox(
              width: 600,
              height: 460,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'เลือกช่องตัวเลขสำหรับยอดรวม',
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    const Divider(),
                    Text(
                      'สูตร: ' +
                          (ids.isEmpty
                              ? '—'
                              : [
                                  for (var i = 0; i < ids.length; i++)
                                    (i == 0 ? '' : '${ops[i]} ') +
                                        available[ids[i]]!,
                                ].join(' ')),
                    ),
                    if (rows.isEmpty)
                      const Text('เพิ่มช่องตัวเลขในแบบฟอร์มก่อน'),
                    Expanded(
                      child: ReorderableListView.builder(
                        buildDefaultDragHandles: false,
                        itemCount: rows.length,
                        onReorder: (from, to) {
                          if (from >= ids.length) return;
                          if (to > from) to--;
                          move(from, to.clamp(0, ids.length - 1).toInt());
                        },
                        itemBuilder: (ctx, i) {
                          final id = rows[i], checked = i < ids.length;
                          return Row(
                            key: ValueKey(id),
                            children: [
                              if (checked)
                                ReorderableDragStartListener(
                                  index: i,
                                  child: const Icon(Icons.drag_indicator),
                                ),
                              Checkbox(
                                value: checked,
                                onChanged: (_) => refresh(() {
                                  if (checked) {
                                    ids.removeAt(i);
                                    ops.removeAt(i);
                                  } else {
                                    ids.add(id);
                                    ops.add('+');
                                  }
                                }),
                              ),
                              Expanded(child: Text(available[id]!)),
                              if (checked && i > 0)
                                DropdownButton<String>(
                                  value: ops[i],
                                  items: [
                                    for (final op in ['+', '−', '×', '÷'])
                                      DropdownMenuItem(
                                        value: op,
                                        child: Text(op),
                                      ),
                                  ],
                                  onChanged: (op) =>
                                      refresh(() => ops[i] = op!),
                                ),
                              if (checked) ...[
                                IconButton(
                                  tooltip: 'เลื่อนขึ้น',
                                  onPressed: i > 0
                                      ? () => move(i, i - 1)
                                      : null,
                                  icon: const Icon(Icons.arrow_upward),
                                ),
                                IconButton(
                                  tooltip: 'เลื่อนลง',
                                  onPressed: i + 1 < ids.length
                                      ? () => move(i, i + 1)
                                      : null,
                                  icon: const Icon(Icons.arrow_downward),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('ปิด'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('ตกลง'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (saved == true && mounted)
      change(() {
        field['sources'] = ids;
        field['operators'] = {
          for (var i = 0; i < ids.length; i++) ids[i]: ops[i],
        };
      });
  }

  Widget fieldView(FormNode f) {
    final type = f['type'], name = f['name'] as String;
    if (type == 'tabs') {
      final tabs = children(f, 'tabs'),
          i = (activeTabs[f] ?? 0).clamp(0, tabs.length - 1),
          t = tabs[i];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(name)),
              if (edit) const Chip(label: Text('แท๊บ')),
            ],
          ),
          Wrap(
            spacing: 6,
            children: [
              for (int j = 0; j < tabs.length; j++)
                ChoiceChip(
                  label: Text(tabs[j]['name']),
                  selected: j == i,
                  onSelected: (_) => setState(() {
                    activeTabs[f] = j;
                    target = children(
                      tabs[j],
                      'cards',
                    ).expand((c) => children(c, 'rows')).firstOrNull;
                    selected = null;
                  }),
                ),
              if (edit) ...[
                tool('+ เพิ่มแท็บ', () async {
                  final v = await ask('เพิ่มแท็บ', 'แท็บ ${tabs.length + 1}');
                  if (v != null && mounted) {
                    change(() {
                      tabs.add({'name': v, ...emptyLayout()});
                      activeTabs[f] = tabs.length - 1;
                      target = children(
                        children(tabs.last, 'cards').first,
                        'rows',
                      ).first;
                      selected = null;
                    });
                  }
                }),
                tool('เปลี่ยนชื่อแท็บ', () => rename(t)),
                tool(
                  'ลบแท็บ',
                  () => remove('แท็บ', () {
                    tabs.removeAt(i);
                    if (tabs.isEmpty) removeFrom(widget.layout, f);
                  }),
                ),
              ],
            ],
          ),
          cards(t),
        ],
      );
    }
    if (type == 'sum')
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(name),
            Text(
              result(f),
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ],
        ),
      );
    if (type == 'heading' || type == 'note') {
      return Text(
        name,
        style: type == 'heading'
            ? Theme.of(context).textTheme.titleMedium
            : null,
      );
    }
    final label = fieldCaption(f);
    if (type == 'date' || type == 'time') {
      final now = DateTime.now();
      String two(int value) => value.toString().padLeft(2, '0');
      final current = type == 'date'
          ? '${two(now.day)}/${two(now.month)}/${now.year}'
          : '${two(now.hour)}:${two(now.minute)}';
      return FormField<String>(
        key: ValueKey(f['id']),
        initialValue:
            widget.answers?[f['id']] ??
            (f['useCurrent'] == true ? current : f['default']?.toString()),
        builder: (state) => InkWell(
          onTap: () async {
            if (type == 'date') {
              final day = await showDatePicker(
                context: context,
                firstDate: DateTime(1900),
                lastDate: DateTime(2200),
                initialDate: DateTime.now(),
              );
              if (day != null && state.mounted) {
                state.didChange(
                  '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}/${day.year}',
                );
                widget.answers?[f['id']] = state.value;
              }
            } else {
              final time = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.now(),
              );
              if (time != null && state.mounted) {
                state.didChange(
                  '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                );
                widget.answers?[f['id']] = state.value;
              }
            }
          },
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: label,
              suffixIcon: Icon(
                type == 'date' ? Icons.calendar_today : Icons.schedule,
              ),
            ),
            child: Text(state.value ?? ''),
          ),
        ),
      );
    }
    if (type == 'select' || type == 'checklist') return selectControl(f, label);
    if (type == 'checkbox') {
      return FormField<bool>(
        initialValue: widget.answers?[f['id']] ?? (f['default'] == 'true'),
        builder: (s) => CheckboxListTile(
          title: Text(label),
          value: s.value,
          onChanged: (value) {
            s.didChange(value);
            widget.answers?[f['id']] = value;
          },
        ),
      );
    }
    if (type == 'file') {
      return InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: const Text('แนบไฟล์'),
      );
    }
    if (type == 'number' || type == 'boundedNumber') {
      final id = f['id'] as String;
      final controller = numberControllers.putIfAbsent(id, () {
        final controller = TextEditingController(
          text: previewNumbers[id] ?? f['default']?.toString() ?? '',
        );
        controller.addListener(() {
          widget.answers?[id] = controller.text;
          if (previewNumbers[id] != controller.text) {
            setState(() => previewNumbers[id] = controller.text);
          }
        });
        return controller;
      });
      return TextFormField(
        key: ValueKey(id),
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(
          decimal: true,
          signed: true,
        ),
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: IconButton(
            tooltip: 'เปิดแป้นตัวเลข',
            icon: const Icon(Icons.dialpad),
            onPressed: () async {
              final value = await openNumberPad(label, controller.text, f);
              if (!mounted || value == null) return;
              controller.value = TextEditingValue(
                text: value,
                selection: TextSelection.collapsed(offset: value.length),
              );
            },
          ),
        ),
      );
    }
    return TextFormField(
      key: ValueKey(f['id']),
      initialValue:
          widget.answers?[f['id']]?.toString() ?? f['default']?.toString(),
      onChanged: (value) => widget.answers?[f['id']] = value,
      maxLines: type == 'textarea' ? 3 : 1,
      decoration: InputDecoration(labelText: label),
    );
  }

  Future<String?> openNumberPad(String title, String value, FormNode config) {
    return showDialog<String>(
      context: context,
      builder: (_) => _NumberPad(title: title, initial: value, config: config),
    );
  }

  void removeFrom(FormNode model, FormNode field) {
    for (final c in children(model, 'cards')) {
      for (final r in children(c, 'rows')) {
        final fields = children(r, 'fields');
        if (fields.remove(field)) return;
        for (final item in fields.where((v) => v['type'] == 'tabs')) {
          for (final t in children(item, 'tabs')) {
            removeFrom(t, field);
          }
        }
      }
    }
  }

  Widget palette(
    Iterable<MapEntry<String, String>> entries, {
    bool linked = false,
  }) => Column(
    spacing: 8,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (linked)
        FilledButton.icon(
          onPressed: chooseLinks,
          icon: const Icon(Icons.link),
          label: const Text('เชื่อมโยงข้อมูล'),
        ),
      if (linked && entries.isEmpty)
        const Text('เลือกคอลัมน์ที่ต้องการนำมาใช้'),
      for (final e in entries)
        Draggable<Object>(
          data: e.key,
          feedback: Material(child: Text(e.value)),
          child: OutlinedButton(
            onPressed: () {
              FormNode? found;
              void find(FormNode m) {
                for (final c in children(m, 'cards')) {
                  for (final r in children(c, 'rows')) {
                    if (identical(r, target)) found = c;
                    for (final f in children(
                      r,
                      'fields',
                    ).where((f) => f['type'] == 'tabs')) {
                      for (final t in children(f, 'tabs')) {
                        find(t);
                      }
                    }
                  }
                }
              }

              find(widget.layout);
              final list = children(widget.layout, 'cards');
              final c = found ?? list.firstOrNull;
              if (c == null || children(c, 'rows').isEmpty) {
                widget.warn?.call('เพิ่มการ์ดและแถวก่อนเลือกช่อง');
                return;
              }
              insert(
                c,
                found == null ? children(c, 'rows').first : target!,
                e.key,
              );
            },
            child: Text(e.value),
          ),
        ),
    ],
  );
  Widget orderButtons(FormNode field) {
    final scope = containingLayout(widget.layout, field);
    if (scope == null) return const SizedBox.shrink();
    final slots = [
      for (final row in layoutRows(scope))
        for (int i = 0; i < children(row, 'fields').length; i++)
          (row: row, index: i),
    ];
    final at = slots.indexWhere(
      (s) => identical(children(s.row, 'fields')[s.index], field),
    );
    Widget moveButton(String label, int next) {
      return TextButton(
        onPressed: next < 0 || next >= slots.length
            ? null
            : () => change(() {
                final source = slots[at], dest = slots[next];
                final from = children(source.row, 'fields'),
                    to = children(dest.row, 'fields');
                from[source.index] = to[dest.index];
                to[dest.index] = field;
                target = dest.row;
              }),
        child: Text(label),
      );
    }

    return Wrap(
      children: [moveButton('↑ ขึ้น', at - 1), moveButton('↓ ลง', at + 1)],
    );
  }

  final choiceCache = <ChoiceDataset, Future<List<FormNode>>>{};
  Widget selectControl(
    FormNode f,
    String label, {
    bool configureDefault = false,
  }) {
    Widget dropdown(Map<String, String> labels) {
      if (f['type'] == 'checklist') {
        final selected = checklistSelections.putIfAbsent(
          f['id'],
          () => <String>{},
        );
        return _Checklist(
          label: label,
          choices: labels,
          visibleRows: f['visibleRows'] ?? 5,
          selected: selected,
          onToggle: (id, checked) => setState(() {
            if (checked) {
              selected.add(id);
            } else {
              selected.remove(id);
            }
            widget.answers?[f['id']] = selected.toList();
          }),
        );
      }
      return choiceDropdown(
        label,
        labels,
        widget.answers?[f['id']] ?? f['default'],
        (v) {
          if (configureDefault) change(() => f['default'] = v);
          if (widget.answers != null)
            setState(() => widget.answers![f['id']] = v);
        },
      );
    }

    if (f['source']?['mode'] != 'lookup') {
      return dropdown({
        if (configureDefault) '': 'ไม่ระบุ',
        for (final item in fixedChoices(f)) item['id']: item['label'],
      });
    }
    final dataset = ChoiceDataset.from(f);
    if (dataset == null || widget.loadChoices == null)
      return const Text('ไม่พบแหล่งข้อมูล');
    return FutureBuilder<List<FormNode>>(
      future: choiceCache.putIfAbsent(
        dataset,
        () => widget.loadChoices!(dataset),
      ),
      builder: (_, snap) {
        if (snap.hasError)
          return Text(
            '$label · อ่านข้อมูลไม่ได้ โปรดตรวจสิทธิ์ของหน้าจอต้นทาง',
          );
        if (!snap.hasData) return const LinearProgressIndicator();
        final rows = filterSourceRows(
          snap.requireData,
          f['source']['filter'],
        ).where((item) => item[dataset.primary] != null).toList();
        final labels = <String, String>{
          if (configureDefault) '': 'ไม่ระบุ',
          for (final item in rows)
            item[dataset.primary].toString(): dataset.displayLabel(
              item,
              f['source']['column'],
              f['source']['showCodeAndName'] == true,
            ),
        };
        if (f['displayOnly'] == true) {
          final theme = Theme.of(context);
          final content = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                labels.values.firstOrNull ?? '—',
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          );
          if (f['showBorder'] != true) return content;
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border: Border.all(color: theme.colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(4),
            ),
            child: content,
          );
        }
        if (f['type'] == 'checklist') return dropdown(labels);
        return FormField<String>(
          key: ValueKey((f['id'], configureDefault, dataset)),
          initialValue: f['default']?.toString(),
          builder: (state) {
            void select(String? id) {
              if (id == null) return;
              state.didChange(id);
              if (configureDefault) change(() => f['default'] = id);
            }

            return choiceDropdown(
              label,
              labels,
              state.value,
              select,
              onSearch: () async {
                final id = await searchSourceChoice(
                  state.context,
                  dataset,
                  rows,
                  state.value,
                );
                if (state.mounted) select(id);
              },
            );
          },
        );
      },
    );
  }

  Future<void> editChoices(FormNode f) async {
    final source = await showDialog<FormNode>(
      context: context,
      builder: (_) => ChoiceSourceDialog(
        allowed: widget.allowed,
        sourceColumns: widget.sourceColumns,
        field: f,
        load:
            widget.loadChoices ??
            (_) => Future.error(StateError('ไม่พบแหล่งข้อมูล')),
      ),
    );
    if (source == null || !mounted) return;
    change(() {
      final oldDataset = ChoiceDataset.from(f);
      final oldFilter = f['source']?['filter'];
      f['source'] = source;
      f.remove('options');
      if (oldDataset != ChoiceDataset.from(f) ||
          jsonEncode(oldFilter) != jsonEncode(source['filter']) ||
          (source['mode'] == 'fixed' &&
              !fixedChoices(f).any((item) => item['id'] == f['default'])))
        f.remove('default');
      choiceCache.clear();
    });
  }

  static const linkedModes = {
    'display': 'แสดงอย่างเดียว',
    'checklist': 'Checklist เลือกหลายค่า',
    'select': 'รายการให้เลือก',
    'checkbox': 'ช่องติ๊ก',
  };

  bool isLinkedColumn(FormNode f) {
    if (f['linkedColumn'] != null) return true;
    // Older linked fields stored the lookup and the form-level selection.
    final dataset = ChoiceDataset.from(f);
    final column = f['source']?['column'];
    return dataset != null &&
        column is String &&
        f['type'] == 'select' &&
        f['name'] == '${dataset.caption} · ${dataset.columns[column]}' &&
        (widget.layout['linkedColumns'] as List? ?? []).contains(
          linkKey(dataset, column),
        );
  }

  Widget linkedModePicker(FormNode f) => choiceDropdown(
    'รูปแบบการแสดงข้อมูลที่เชื่อมโยง',
    linkedModes,
    f['displayOnly'] == true ? 'display' : f['type'],
    (mode) {
      if (mode == null) return;
      change(() {
        f['linkedColumn'] ??= linkKey(
          ChoiceDataset.from(f)!,
          f['source']['column'],
        );
        f['displayOnly'] = mode == 'display';
        f['type'] = mode == 'display' ? 'select' : mode;
        if (mode == 'checklist') f['visibleRows'] ??= 5;
        if (mode == 'display') f['required'] = false;
        f.remove('default');
        checklistSelections.remove(f['id']);
      });
    },
  );

  Widget properties(FormNode f) => Column(
    spacing: 8,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      orderButtons(f),
      if (isLinkedColumn(f)) linkedModePicker(f),
      if (isLinkedColumn(f) && f['displayOnly'] == true)
        CheckboxListTile(
          title: const Text('แสดงกรอบ'),
          value: f['showBorder'] == true,
          onChanged: (value) => change(() => f['showBorder'] = value == true),
        ),
      tool('เปลี่ยนชื่อ • ${f['name']}', () => rename(f)),
      if (f['type'] == 'sum')
        tool(
          'เลือกช่องตัวเลข (${sources(f).length} ช่อง)',
          () => chooseSources(f),
        ),
      if (f['type'] == 'boundedNumber') ...[
        for (final key in ['min', 'max'])
          TextFormField(
            key: ValueKey('${f['id']}-$key'),
            initialValue: f[key] ?? '',
            decoration: InputDecoration(
              labelText: key == 'min' ? 'ค่าต่ำสุด' : 'ค่าสูงสุด',
            ),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            onChanged: (v) => change(() => f[key] = v.trim()),
          ),
        CheckboxListTile(
          title: const Text('ว่างได้'),
          value: f['required'] != true,
          onChanged: (v) => change(() => f['required'] = v != true),
        ),
        CheckboxListTile(
          title: const Text('ตรวจสอบค่าต่ำสุดและสูงสุด'),
          value: f['checkBounds'] == true,
          onChanged: (v) => change(() => f['checkBounds'] = v == true),
        ),
      ] else if (f['displayOnly'] != true &&
          !['note', 'heading', 'tabs', 'sum'].contains(f['type']))
        CheckboxListTile(
          title: const Text('จำเป็นต้องกรอก'),
          value: f['required'] == true,
          onChanged: (v) => change(() => f['required'] = v),
        ),
      if (['date', 'time'].contains(f['type']))
        CheckboxListTile(
          title: Text(
            f['type'] == 'date' ? 'ใช้วันที่ปัจจุบัน' : 'ใช้เวลาปัจจุบัน',
          ),
          value: f['useCurrent'] == true,
          onChanged: (value) => change(() => f['useCurrent'] = value == true),
        ),
      if (f['useCurrent'] != true &&
          ![
            'note',
            'heading',
            'tabs',
            'file',
            'sum',
            'select',
            'checklist',
          ].contains(f['type']))
        TextFormField(
          key: ValueKey('${f['id']}-default'),
          initialValue: f['default'] ?? '',
          decoration: const InputDecoration(labelText: 'ค่าเริ่มต้น'),
          onChanged: (v) {
            change(() => f['default'] = v);
          },
        ),
      if (f['type'] == 'select' || f['type'] == 'checklist') ...[
        Text(
          'แหล่งตัวเลือก · ${ChoiceDataset.from(f)?.caption ?? 'กำหนดค่าเอง'}',
        ),
        if (!isLinkedColumn(f))
          OutlinedButton(
            onPressed: () => editChoices(f),
            child: const Text('ตั้งค่าแหล่งตัวเลือก'),
          ),
        if (f['type'] == 'checklist')
          TextFormField(
            key: ValueKey('${f['id']}-rows'),
            initialValue: (f['visibleRows'] ?? 5).toString(),
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'จำนวนรายการที่มองเห็น',
            ),
            autovalidateMode: AutovalidateMode.onUserInteraction,
            validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1
                ? 'ระบุจำนวนเต็มตั้งแต่ 1 ขึ้นไป'
                : null,
            onChanged: (text) {
              final n = int.tryParse(text);
              if (n != null && n > 0) change(() => f['visibleRows'] = n);
            },
          )
        else if (f['displayOnly'] != true)
          selectControl(f, 'ค่าเริ่มต้น', configureDefault: true),
      ],
      tool('ลบช่อง', () => remove('ช่อง', () => removeFrom(widget.layout, f))),
    ],
  );
  @override
  Widget build(BuildContext context) {
    if (!edit) {
      return LayoutBuilder(
        builder: (context, bounds) {
          final compact = bounds.maxWidth < 600;
          final media = MediaQuery.of(context);
          final theme = Theme.of(context);
          final inputTheme = theme.inputDecorationTheme;
          return MediaQuery(
            data: media.copyWith(
              textScaler: compact
                  ? media.textScaler.clamp(minScaleFactor: 1.2)
                  : media.textScaler,
            ),
            child: Theme(
              data: compact
                  ? theme.copyWith(
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      visualDensity: VisualDensity.standard,
                      inputDecorationTheme: inputTheme.copyWith(
                        isDense: false,
                        constraints: const BoxConstraints(minHeight: 56),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 16,
                        ),
                      ),
                    )
                  : theme,
              child: cards(widget.layout),
            ),
          );
        },
      );
    }
    return LayoutBuilder(
      builder: (_, b) {
        final theme = Theme.of(context);
        Widget section(String caption, Widget content) => Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: () => setState(() {
                    if (!collapsedSections.add(caption))
                      collapsedSections.remove(caption);
                  }),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          caption,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      Icon(
                        collapsedSections.contains(caption)
                            ? Icons.expand_more
                            : Icons.expand_less,
                      ),
                    ],
                  ),
                ),
                Offstage(
                  offstage: collapsedSections.contains(caption),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [const Divider(height: 24), content],
                  ),
                ),
              ],
            ),
          ),
        );
        final tools = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            section(
              'เชื่อมโยงข้อมูล',
              palette(linkedTools.entries, linked: true),
            ),
            section(
              'เพิ่มองค์ประกอบ',
              palette([
                fieldTypes.entries.last,
                ...fieldTypes.entries.where((entry) => entry.key != 'tabs'),
              ]),
            ),
          ],
        );
        final canvas = section(
          'ผังแบบฟอร์ม',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: history.isEmpty ? null : undo,
                  icon: const Icon(Icons.undo),
                  label: const Text('ย้อนกลับ'),
                ),
              ),
              Container(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                padding: const EdgeInsets.all(8),
                child: cards(widget.layout),
              ),
            ],
          ),
        );
        final settings = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            if (widget.settings != null)
              section('ตั้งค่าแม่แบบ', widget.settings!),
            section(
              'ตั้งค่าองค์ประกอบ',
              selected == null
                  ? const Text('เลือกช่องที่ต้องการตั้งค่า')
                  : properties(selected!),
            ),
          ],
        );
        if (b.maxWidth < 900) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [tools, canvas, settings],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Expanded(flex: 5, child: tools),
            Expanded(flex: 25, child: canvas),
            Expanded(flex: 10, child: settings),
          ],
        );
      },
    );
  }
}

class _NumberPad extends StatefulWidget {
  const _NumberPad({
    required this.title,
    required this.initial,
    required this.config,
  });
  final String title, initial;
  final FormNode config;
  @override
  State<_NumberPad> createState() => _NumberPadState();
}

class _NumberPadState extends State<_NumberPad> {
  late final controller = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.initial,
      selection: TextSelection(
        baseOffset: 0,
        extentOffset: widget.initial.length,
      ),
    ),
  );
  String? error;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void press(String key) {
    final old = controller.text;
    final selection = controller.selection;
    var start = selection.isValid ? selection.start : old.length;
    var end = selection.isValid ? selection.end : old.length;
    var insert = key;
    switch (key) {
      case 'เริ่มใหม่':
        start = 0;
        end = old.length;
        insert = '';
        break;
      case 'ลบตัวท้าย':
        if (start == end && start > 0) start--;
        insert = '';
        break;
      case '±':
        start = 0;
        end = old.startsWith('-') ? 1 : 0;
        insert = end == 0 ? '-' : '';
        break;
    }
    final text = old.replaceRange(start, end, insert);
    if (key == '.' && text.indexOf('.') != text.lastIndexOf('.')) return;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: key == '±' ? text.length : start + insert.length,
      ),
    );
    if (error != null) setState(() => error = null);
  }

  void apply() {
    final text = controller.text.trim();
    final config = widget.config;
    final n = double.tryParse(text);
    String? message;
    if (text.isEmpty) {
      if (config['required'] == true) message = 'กรุณากรอกตัวเลข';
    } else if (n == null || !n.isFinite) {
      message = 'กรุณากรอกตัวเลข';
    } else if (config['checkBounds'] == true) {
      final min = double.tryParse(config['min'] ?? ''),
          max = double.tryParse(config['max'] ?? '');
      if (min != null && n < min) message = 'ค่าต้องไม่น้อยกว่า $min';
      if (max != null && n > max) message = 'ค่าต้องไม่เกิน $max';
    }
    if (message != null) {
      setState(() => error = message);
      return;
    }
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
    child: SizedBox(
      width: 360,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'ปิด',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const Divider(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.none,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 28),
                decoration: InputDecoration(
                  labelText: 'ค่าตัวเลข',
                  errorText: error,
                ),
                onChanged: (_) {
                  if (error != null) setState(() => error = null);
                },
                onSubmitted: (_) => apply(),
              ),
            ),
            LayoutBuilder(
              builder: (context, bounds) {
                final size = ((bounds.maxWidth - 16) / 3)
                    .clamp(0.0, double.infinity)
                    .toDouble();
                return Column(
                  spacing: 8,
                  children: [
                    for (final row in ['123', '456', '789', '±0.'])
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 8,
                        children: [
                          for (final key in row.split(''))
                            SizedBox(
                              width: size,
                              height: 52,
                              child: OutlinedButton(
                                onPressed: () => press(key),
                                child: Text(
                                  key,
                                  style: const TextStyle(fontSize: 24),
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                );
              },
            ),
            const Divider(height: 24),
            Row(
              children: [
                for (final key in ['เริ่มใหม่', 'ลบตัวท้าย'])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: SizedBox(
                        height: 48,
                        child: OutlinedButton(
                          onPressed: () => press(key),
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            foregroundColor: key == 'เริ่มใหม่'
                                ? Theme.of(context).colorScheme.error
                                : null,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(key),
                          ),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                        ),
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('ยกเลิก'),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: apply,
                        style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('ตกลง'),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _Checklist extends StatefulWidget {
  const _Checklist({
    required this.label,
    required this.choices,
    required this.visibleRows,
    required this.selected,
    required this.onToggle,
  });
  final String label;
  final Map<String, String> choices;
  final int visibleRows;
  final Set<String> selected;
  final void Function(String, bool) onToggle;
  @override
  State<_Checklist> createState() => _ChecklistState();
}

class _ChecklistState extends State<_Checklist> {
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.choices.entries.toList();
    final rowHeight =
        MediaQuery.textScalerOf(
          context,
        ).scale(16).clamp(16.0, double.infinity).toDouble() *
        3;
    final visible = entries.length < widget.visibleRows
        ? entries.length
        : widget.visibleRows;
    return InputDecorator(
      decoration: InputDecoration(
        labelText: widget.label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
      child: entries.isEmpty
          ? const Text('ไม่พบข้อมูล')
          : SizedBox(
              height: visible * rowHeight,
              child: Scrollbar(
                controller: scroll,
                thumbVisibility: entries.length > visible,
                child: ListView.builder(
                  controller: scroll,
                  itemExtent: rowHeight,
                  itemCount: entries.length,
                  itemBuilder: (_, index) {
                    final item = entries[index];
                    return CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        item.value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      value: widget.selected.contains(item.key),
                      onChanged: (v) => widget.onToggle(item.key, v == true),
                    );
                  },
                ),
              ),
            ),
    );
  }
}
