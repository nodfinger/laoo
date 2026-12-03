import 'package:flutter/material.dart';
import 'package:laoo_shared_core/laoo_shared_core.dart';
import 'purchasing_feature_host.dart';
import 'purchasing_route_contract.dart';
import 'purchasing_standard_time_page.dart';

class PurchasingSettingsPage extends StatefulWidget {
  const PurchasingSettingsPage({super.key});
  @override
  State<PurchasingSettingsPage> createState() => _PurchasingSettingsPageState();
}

class _PurchasingSettingsPageState extends State<PurchasingSettingsPage> {
  late final JsonApiClient api;
  List<Map<String, dynamic>> units = [], employees = [], assignments = [];
  int? selectedUnit, department;
  int selectedTab = 0;
  late final Future<dynamic> approvalAvailability;
  Widget? accessPanel;
  final pendingAssignments = <int, Set<int>>{};
  late final caption = resolvePurchasingMenuTitle(
    PurchasingMenuCodes.settings,
    'กำหนดค่าระบบ',
  );
  bool primaryDirty = false;
  String search = '';
  bool loading = true, saving = false, canEdit = false;
  Set<int> selected = {};
  int? primaryDivision;
  Set<int> primaryDepartments = {};
  bool primaryLoading = true, primaryLoaded = false;

  @override
  void initState() {
    super.initState();
    api = createPurchasingApiClient();
    approvalAvailability = api.get(
      '/api/company/approval-assignment/purchasing-availability',
    );
    load();
    loadPrimary();
  }

  Future<void> loadPrimary() async {
    try {
      final data =
          await api.get('/api/purchasing/responsibility/primary-organization')
              as Map;
      if (!mounted) return;
      setState(() {
        primaryDivision = (data['divisionId'] as num?)?.toInt();
        primaryDepartments = (data['departmentIds'] as List? ?? const [])
            .map((id) => (id as num).toInt())
            .toSet();
        primaryLoading = false;
        primaryLoaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => primaryLoading = false);
      showPurchasingMessage(
        context,
        message: 'โหลดหน่วยงานหลักไม่สำเร็จ',
        error: true,
      );
    }
  }

  Future<void> choosePrimaryDivision(
    List<Map<String, dynamic>> divisions,
  ) async {
    var query = '';
    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final filtered = divisions
              .where((unit) => '${unit['name']}'.toLowerCase().contains(query))
              .toList();
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
            constraints: const BoxConstraints(maxWidth: 520),
            title: const Text('เลือกฝ่ายที่รับผิดชอบหลัก'),
            content: SizedBox(
              width: 460,
              height: 400,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(height: 1),
                  const SizedBox(height: 16),
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'ค้นหาฝ่าย',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (value) =>
                        update(() => query = value.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('ไม่พบฝ่าย'))
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 0.6, thickness: 0.6),
                            itemBuilder: (_, index) {
                              final unit = filtered[index];
                              final id = (unit['id'] as num).toInt();
                              return ListTile(
                                title: Text('${unit['name']}'),
                                selected: id == primaryDivision,
                                onTap: () => Navigator.pop(dialogContext, id),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              SizedBox(
                width: double.maxFinite,
                child: Column(
                  children: [
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        child: const Text('ปิด'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || result == null || result == primaryDivision) return;
    setState(() {
      primaryDirty = true;
      primaryDivision = result;
      primaryDepartments.clear();
    });
  }

  @override
  void dispose() {
    disposePurchasingApiClient(api);
    super.dispose();
  }

  Future<void> load() async {
    try {
      final data = Map<String, dynamic>.from(
        await api.get('/api/purchasing/responsibility') as Map,
      );
      if (!mounted) return;
      setState(() {
        units = (data['units'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        employees = (data['employees'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        assignments = (data['assignments'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        canEdit = data['canEdit'] == true;
        loading = false;
        final purchasingDepartment = units
            .where(
              (unit) =>
                  unit['type'] == 'DEP' &&
                  '${unit['name']}'.trim().contains('จัดซื้อ'),
            )
            .firstOrNull;
        department ??= purchasingDepartment == null
            ? null
            : (purchasingDepartment['id'] as num).toInt();
        selectedUnit ??= units.isEmpty
            ? null
            : (units.first['id'] as num).toInt();
        selectUnit(selectedUnit);
      });
    } catch (_) {
      if (mounted) {
        setState(() => loading = false);
        showPurchasingMessage(
          context,
          message: 'โหลดข้อมูลผู้รับผิดชอบไม่สำเร็จ',
          error: true,
        );
      }
    }
  }

  void selectUnit(int? id) {
    selectedUnit = id;
    selected =
        pendingAssignments[id] ??
        assignments
            .where((a) => a['unitId'] == id)
            .map((a) => (a['employeeId'] as num).toInt())
            .toSet();
  }

  int assignmentCount(int unitId) =>
      pendingAssignments[unitId]?.length ??
      assignments.where((assignment) => assignment['unitId'] == unitId).length;

  Future<void> save() async {
    if (selectedUnit == null) return;
    setState(() => saving = true);
    try {
      if (primaryDirty) {
        await api.put(
          '/api/purchasing/responsibility/primary-organization',
          body: {
            'divisionId': primaryDivision,
            'departmentIds': primaryDepartments.toList(),
          },
        );
        primaryDirty = false;
      }
      for (final unit in pendingAssignments.keys.toList()) {
        await api.put(
          '/api/purchasing/responsibility/$unit',
          body: pendingAssignments[unit]!.toList(),
        );
        pendingAssignments.remove(unit);
      }
      if (!mounted) return;
      showPurchasingMessage(context, message: 'บันทึกผู้รับผิดชอบแล้ว');
      await load();
    } catch (_) {
      if (mounted)
        showPurchasingMessage(
          context,
          message: 'บันทึกผู้รับผิดชอบไม่สำเร็จ',
          error: true,
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = purchasingUiTokens.primaryColor;
    Widget unitTile(Map<String, dynamic> unit) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      title: Row(
        children: [
          Expanded(child: Text('${unit['name']}')),
          _employeeCountBadge(
            assignmentCount((unit['id'] as num).toInt()),
            primary,
          ),
        ],
      ),
      selected: unit['id'] == selectedUnit,
      selectedTileColor: primary.withValues(alpha: .10),
      onTap: saving
          ? null
          : () => setState(() => selectUnit((unit['id'] as num).toInt())),
    );
    final divisions = units.where((u) => u['type'] == 'DIV').toList();
    final departments = units.where((u) => u['type'] == 'DEP').toList();
    final current = units.where((u) => u['id'] == selectedUnit).firstOrNull;
    return buildPurchasingWorkspaceShell(
      pageTitle: 'กำหนดค่าระบบจัดซื้อ',
      activeMenu: PurchasingMenuCodes.settings,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 16),
        children: [
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: FutureBuilder<String>(
                future: caption,
                builder: (_, s) => Text(
                  s.data ?? 'กำหนดค่าระบบ',
                  style: purchasingUiTokens.captionStyle,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Row(
              children: [
                for (final tab in [0, 1, 2, 3, 4])
                  TextButton(
                    onPressed: () => setState(() => selectedTab = tab),
                    style: TextButton.styleFrom(
                      backgroundColor: selectedTab == tab
                          ? primary.withValues(alpha: .12)
                          : null,
                    ),
                    child: Text(
                      [
                        'กำหนดความรับผิดชอบ',
                        'การเข้าถึงข้อมูล',
                        'กำหนดการอนุมัติ',
                        'เวลามาตรฐาน',
                        'ลำดับข้อมูล',
                      ][tab],
                    ),
                  ),
              ],
            ),
          ),
          if (selectedTab == 1 || accessPanel != null)
            Offstage(
              offstage: selectedTab != 1,
              child: accessPanel ??=
                  (purchasingAccessBuilder == null
                      ? null
                      : Column(
                          children: [
                            for (final code in ['69002', '69003'])
                              purchasingAccessBuilder!(code),
                          ],
                        )) ??
                  const Text('ไม่สามารถเปิดการเข้าถึงข้อมูลได้'),
            ),
          if (selectedTab == 2)
            FutureBuilder<dynamic>(
              future: approvalAvailability,
              builder: (context, snapshot) {
                if (!snapshot.hasData && !snapshot.hasError)
                  return const Center(child: CircularProgressIndicator());
                if (snapshot.hasError)
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('????????????????????????????????????????'),
                    ),
                  );
                if (snapshot.data is! Map || snapshot.data['enabled'] != true)
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('????????????????????????????????????'),
                    ),
                  );
                return SizedBox(
                  height: (MediaQuery.sizeOf(context).height - 220).clamp(
                    300.0,
                    double.infinity,
                  ),
                  child:
                      purchasingApprovalBuilder?.call() ??
                      const Text('???????????????????????????????????'),
                );
              },
            )
          else if (selectedTab == 4)
            SizedBox(
              height: MediaQuery.sizeOf(context).height.clamp(500.0, 1200.0),
              child:
                  purchasingNumberFormatBuilder?.call() ??
                  const Text('ไม่สามารถเปิดลำดับข้อมูลได้'),
            )
          else if (selectedTab == 3)
            if (!primaryLoading && !primaryLoaded)
              Card(
                child: ListTile(
                  title: const Text('โหลดหน่วยงานหลักไม่สำเร็จ'),
                  trailing: TextButton(
                    onPressed: () {
                      setState(() => primaryLoading = true);
                      loadPrimary();
                    },
                    child: const Text('ลองใหม่'),
                  ),
                ),
              )
            else
              PurchasingStandardTimePage(
                api: api,
                employees: employees,
                departmentIds: primaryDepartments,
                canEdit: canEdit,
                ready: !loading && primaryLoaded,
              )
          else if (selectedTab == 1)
            const SizedBox.shrink()
          else if (loading)
            const Center(child: CircularProgressIndicator())
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final left = Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ฝ่ายและแผนก',
                          style: purchasingUiTokens.captionStyle,
                        ),
                        const Divider(thickness: .6),
                        for (final div in divisions) ...[
                          Card(
                            margin: EdgeInsets.zero,
                            child: ExpansionTile(
                              initiallyExpanded: false,
                              tilePadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              title: Row(
                                children: [
                                  Expanded(child: Text('${div['name']}')),
                                  _employeeCountBadge(
                                    assignmentCount((div['id'] as num).toInt()),
                                    primary,
                                  ),
                                ],
                              ),
                              backgroundColor: div['id'] == selectedUnit
                                  ? primary.withValues(alpha: .10)
                                  : null,
                              collapsedBackgroundColor:
                                  div['id'] == selectedUnit
                                  ? primary.withValues(alpha: .10)
                                  : null,
                              onExpansionChanged: saving
                                  ? null
                                  : (_) => setState(
                                      () => selectUnit(
                                        (div['id'] as num).toInt(),
                                      ),
                                    ),
                              children: [
                                for (final dep in departments.where(
                                  (d) => d['parentId'] == div['id'],
                                )) ...[
                                  const Divider(height: 1, thickness: .6),
                                  unitTile(dep),
                                ],
                              ],
                            ),
                          ),
                          if (div != divisions.last)
                            const Divider(height: 0.6, thickness: 0.6),
                        ],
                      ],
                    ),
                  ),
                );
                final primaryCard = Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'ฝ่าย / แผนกที่รับผิดชอบหลัก',
                          style: purchasingUiTokens.captionStyle,
                        ),
                        const Divider(),
                        const SizedBox(height: 12),
                        if (primaryLoading)
                          const Center(child: CircularProgressIndicator())
                        else if (!primaryLoaded)
                          TextButton(
                            onPressed: () {
                              setState(() => primaryLoading = true);
                              loadPrimary();
                            },
                            child: const Text('โหลดหน่วยงานหลักอีกครั้ง'),
                          )
                        else ...[
                          TextFormField(
                            key: ValueKey(primaryDivision),
                            initialValue:
                                '${divisions.where((unit) => unit['id'] == primaryDivision).firstOrNull?['name'] ?? ''}',
                            readOnly: true,
                            enabled: canEdit && !saving,
                            decoration: const InputDecoration(
                              labelText: 'ฝ่ายที่รับผิดชอบหลัก',
                              suffixIcon: Icon(Icons.search),
                            ),
                            onTap: () => choosePrimaryDivision(divisions),
                          ),
                          const SizedBox(height: 12),
                          const Text('แผนกที่รับผิดชอบหลัก'),
                          if (primaryDivision == null)
                            const Text('เลือกฝ่ายก่อน')
                          else if (!departments.any(
                            (unit) => unit['parentId'] == primaryDivision,
                          ))
                            const Text('ไม่พบแผนกในฝ่ายนี้')
                          else
                            for (final unit in departments.where(
                              (unit) => unit['parentId'] == primaryDivision,
                            ))
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text('${unit['name']}'),
                                value: primaryDepartments.contains(unit['id']),
                                onChanged: !canEdit || saving
                                    ? null
                                    : (value) => setState(() {
                                        primaryDirty = true;
                                        final id = (unit['id'] as num).toInt();
                                        if (value == true) {
                                          primaryDepartments.add(id);
                                        } else {
                                          primaryDepartments.remove(id);
                                        }
                                      }),
                              ),
                        ],
                      ],
                    ),
                  ),
                );
                final employeeCard = Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'พนักงานผู้รับผิดชอบ · ${current?['name'] ?? '-'}',
                          style: purchasingUiTokens.captionStyle,
                        ),
                        if (current != null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: _employeeCountBadge(
                                assignmentCount((current['id'] as num).toInt()),
                                primary,
                              ),
                            ),
                          ),
                        if (current?['type'] == 'DIV')
                          const Text('ดูแลทุกแผนกในฝ่ายนี้'),
                        const Divider(thickness: .6),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<int?>(
                          value: department,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: 'แผนกของพนักงาน',
                            floatingLabelBehavior: FloatingLabelBehavior.always,
                            labelStyle: Theme.of(
                              context,
                            ).textTheme.titleMedium?.copyWith(color: primary),
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: null,
                              child: Text('ทุกแผนก'),
                            ),
                            for (final d in departments)
                              DropdownMenuItem(
                                value: (d['id'] as num).toInt(),
                                child: Text('${d['name']}'),
                              ),
                          ],
                          onChanged: (v) => setState(() => department = v),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          decoration: const InputDecoration(
                            labelText: 'ค้นหาพนักงาน',
                            prefixIcon: Icon(Icons.search),
                          ),
                          onChanged: (v) =>
                              setState(() => search = v.trim().toLowerCase()),
                        ),
                        const SizedBox(height: 12),
                        for (final e in employees.where(
                          (e) =>
                              (department == null ||
                                  e['departmentId'] == department) &&
                              '${e['name']} ${e['nickname']}'
                                  .toLowerCase()
                                  .contains(search),
                        )) ...[
                          CheckboxListTile(
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    '${e['name']}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: primary.withValues(alpha: .12),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '${e['department']}',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: primary),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            value: selected.contains(e['id']),
                            onChanged:
                                !canEdit || saving || selectedUnit == null
                                ? null
                                : (v) => setState(() {
                                    final id = (e['id'] as num).toInt();
                                    if (v == true) {
                                      selected.add(id);
                                    } else {
                                      selected.remove(id);
                                    }
                                    pendingAssignments[selectedUnit!] =
                                        selected;
                                  }),
                          ),
                          const Divider(height: 1, thickness: .6),
                        ],
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton.icon(
                            onPressed:
                                canEdit && !saving && selectedUnit != null
                                ? save
                                : null,
                            icon: const Icon(Icons.save_outlined),
                            label: const Text('บันทึก'),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
                final right = Column(
                  children: [
                    primaryCard,
                    const SizedBox(height: 12),
                    employeeCard,
                  ],
                );
                return constraints.maxWidth < 800
                    ? Column(children: [left, right])
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 2, child: left),
                          const SizedBox(width: 12),
                          Expanded(flex: 3, child: right),
                        ],
                      );
              },
            ),
        ],
      ),
    );
  }

  Widget _employeeCountBadge(int count, Color primary) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: primary.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      '$count คน',
      style: TextStyle(color: primary, fontWeight: FontWeight.w700),
    ),
  );
}
