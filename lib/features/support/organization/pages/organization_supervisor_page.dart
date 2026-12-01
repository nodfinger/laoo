import 'package:flutter/material.dart';

import '../../../../app/theme/laoo_design_tokens.dart';
import '../../../../app/theme/laoo_typography.dart';
import '../../../../app/theme/workspace_theme_presets.dart';
import '../../../../core/api/api_exception.dart';
import '../../../../core/navigation/navigation_menu_repository.dart';
import '../../../../core/widgets/auto_dismiss_message.dart';
import '../../../company/ocr/business_card_ocr_ui.dart';
import '../../employee/data/employee_repository.dart';
import '../data/organization_supervisor_repository.dart';
import 'senior_supervisor_dialog.dart';
import '../../presentation/widgets/support_workspace_shell.dart';

class OrganizationSupervisorPage extends StatefulWidget {
  const OrganizationSupervisorPage({super.key});

  @override
  State<OrganizationSupervisorPage> createState() =>
      _OrganizationSupervisorPageState();
}

class _OrganizationSupervisorPageState
    extends State<OrganizationSupervisorPage> {
  final _repository = OrganizationSupervisorRepository();
  final _employeeRepository = EmployeeRepository(
    scope: EmployeeOwnerScope.company,
  );
  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _employees = [];
  String _caption = 'กำหนดผู้บังคับบัญชา';
  String? _message;
  bool _messageIsError = false;
  bool _loading = true;
  final Set<int> _saving = {};

  @override
  void initState() {
    super.initState();
    _loadCaption();
    _load();
  }

  Future<void> _loadCaption() async {
    final value = await NavigationMenuRepository().resolveMenuName(
      menuCode: '10007',
      routeName: 'companySupervisors',
      fallback: 'กำหนดผู้บังคับบัญชา',
    );
    if (mounted) setState(() => _caption = value);
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final result = await Future.wait([
        _repository.list(),
        _employeeRepository.list(isActive: true, page: 1, pageSize: 500),
      ]);
      final employeeResult = result[1] as EmployeeListResult;
      if (!mounted) return;
      setState(() {
        _rows = List<Map<String, dynamic>>.from(result[0] as List);
        _employees = employeeResult.items
            .map((employee) => employee.toJson())
            .toList(growable: false);
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _message = _error(error, 'โหลดข้อมูลผู้บังคับบัญชาไม่สำเร็จ');
          _messageIsError = true;
        });
      }
    }
  }

  String _error(Object error, String fallback) => error is ApiException
      ? '${error.message}${error.description == null ? '' : '\n${error.description}'}'
      : '$fallback\nรายละเอียดเพิ่มเติม: กรุณาตรวจสอบการเชื่อมต่อแล้วลองใหม่';

  String _type(Map<String, dynamic> row) =>
      row['unitType'] == 'DIV' ? 'DIVISION_MANAGER' : 'DEPARTMENT_HEAD';
  String _label(Map<String, dynamic> row) =>
      row['unitType'] == 'DIV' ? 'ผู้จัดการฝ่าย' : 'หัวหน้าแผนก';
  int? _selected(Map<String, dynamic> row) =>
      (row['employeeId'] as num?)?.toInt();

  Future<void> _save(
    Map<String, dynamic> row,
    int? employeeId,
    WorkspaceThemePreset preset,
  ) async {
    if (employeeId == null) return;
    final unitId = (row['orgUnitId'] as num).toInt();
    setState(() => _saving.add(unitId));
    try {
      await _repository.save(unitId, employeeId, _type(row));
      if (!mounted) return;
      setState(() {
        _message = 'บันทึกผู้บังคับบัญชาสำเร็จ';
        _messageIsError = false;
      });
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = _error(error, 'บันทึกผู้บังคับบัญชาไม่สำเร็จ');
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _saving.remove(unitId));
    }
  }

  Widget _employeeDropdown(
    Map<String, dynamic> row,
    WorkspaceThemePreset preset, {
    double? width,
  }) {
    final unitId = (row['orgUnitId'] as num).toInt();
    final selectedId = _selected(row);
    final employees = _employees.where((employee) {
      final assignedUnitId = row['unitType'] == 'DIV'
          ? (employee['divisionOrgUnitId'] as num?)?.toInt()
          : (employee['departmentOrgUnitId'] as num?)?.toInt();
      return assignedUnitId == unitId ||
          (selectedId != null && employee['employeeId'] == selectedId);
    }).toList();
    return SizedBox(
      width: width ?? 300,
      child: DropdownButtonFormField<int>(
        isExpanded: true,
        initialValue: selectedId,
        style: TextStyle(
          color: preset.textPrimary,
          fontSize: LaooTypography.comboBox,
        ),
        decoration: InputDecoration(
          labelText: _label(row),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(LaooRadius.xs),
            borderSide: BorderSide(color: preset.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(LaooRadius.xs),
            borderSide: BorderSide(color: preset.primary, width: 2),
          ),
        ),
        items: employees.map((employee) {
          final id = (employee['employeeId'] as num).toInt();
          final nick = employee['nickName']?.toString() ?? '';
          return DropdownMenuItem<int>(
            value: id,
            child: Text(
              '${employee['fullName']}${nick.isEmpty ? '' : ' ($nick)'}',
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: TextStyle(
                color: preset.textPrimary,
                fontSize: LaooTypography.comboBox,
              ),
            ),
          );
        }).toList(),
        onChanged: _saving.contains(unitId)
            ? null
            : (value) => _save(row, value, preset),
      ),
    );
  }

  Widget _row(Map<String, dynamic> row, WorkspaceThemePreset preset) {
    final isDivision = row['unitType'] == 'DIV';
    return Padding(
      padding: EdgeInsets.only(left: isDivision ? 0 : 28),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 900;
          final title = Row(
            children: [
              Icon(
                isDivision
                    ? Icons.account_balance_outlined
                    : Icons.subdirectory_arrow_right,
                color: preset.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${row['unitCode']} | ${row['nameTh']}',
                  style: TextStyle(
                    color: preset.textPrimary,
                    fontSize: LaooTypography.sectionTitle,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          );
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title,
                const SizedBox(height: 8),
                _employeeDropdown(row, preset, width: double.infinity),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: title),
              const SizedBox(width: 12),
              _employeeDropdown(row, preset),
            ],
          );
        },
      ),
    );
  }

  Widget _groupBlock(
    Map<String, dynamic> division,
    List<Map<String, dynamic>> departments,
    WorkspaceThemePreset preset,
  ) {
    final divisionId = (division['orgUnitId'] as num).toInt();
    final children = departments
        .where(
          (department) =>
              (department['parentOrgUnitId'] as num?)?.toInt() == divisionId,
        )
        .toList();
    final supervisorName = (division['managerSupervisorName'] as String? ?? '').trim();
    final supervisorNickname = (division['managerSupervisorNickname'] as String? ?? '').trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: LaooColors.white,
        borderRadius: BorderRadius.circular(LaooRadius.xs),
      ),
      child: ExpansionTile(
        key: PageStorageKey('supervisor-$divisionId'),
        initiallyExpanded: false,
        title: Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('${division['unitCode']} | ${division['nameTh']}'),
                  if (supervisorName.isNotEmpty)
                    Container(
                      constraints: const BoxConstraints(maxWidth: 220),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: preset.primary.withValues(alpha: .12), borderRadius: BorderRadius.circular(LaooRadius.xs)),
                      child: Text(
                        supervisorNickname.isEmpty ? supervisorName : '$supervisorName ($supervisorNickname)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: LaooTypography.bodySmall, color: preset.primary),
                      ),
                    ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: _selected(division) == null || _saving.contains(divisionId)
                  ? null
                  : () => _chooseSupervisor(division, preset),
              icon: const Icon(Icons.person_search),
              label: const Text('กำหนดผู้บังคับบัญชา'),
            ),
          ],
        ),
        childrenPadding: const EdgeInsets.all(LaooLayout.cardPadding),
        children: [
          _row(division, preset),
          ...children.expand(
            (department) => [
              const SizedBox(height: 16),
              _row(department, preset),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _chooseSupervisor(
    Map<String, dynamic> row,
    WorkspaceThemePreset preset,
  ) async {
    try {
      final manager = _selected(row);
      if(manager == null) return;
      final people = await _repository.seniorEmployees();
      if(!mounted) return;
      int? rank(Map e) {
        final match = RegExp(r'^R([1-9][0-9]*)$',caseSensitive:false).firstMatch('${e['level']}'.trim());
        return match == null ? null : int.tryParse(match.group(1)!);
      }
      final current = people.where((e)=>e['id']==manager).firstOrNull;
      final managerRank = current == null ? null : rank(current);
      final candidates = people.where((e)=>managerRank!=null && rank(e)!=null && rank(e)! == managerRank - 1).toList();
      final levels = candidates.map((e)=>'${e['level']}').toSet().toList()
        ..sort((a,b)=>int.parse(b.substring(1)).compareTo(int.parse(a.substring(1))));
      String? level = levels.firstOrNull;
      final selected = await showDialog<int>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) {
            final filtered = candidates
                .where((e) => level == null || e['level'] == level)
                .toList();
            return AlertDialog(
              title: const Text('ผู้บังคับบัญชาของผู้จัดการฝ่าย'),
              content: SizedBox(
                width: 520,
                height: 450,
                child: Column(
                  children: [
                    const Divider(thickness: .6),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: level,
                      isExpanded: true,
                      style: businessCardOcrUi(context).inputStyle,
                      decoration: ocrInput(context, 'ระดับตำแหน่งงาน'),
                      items: [
                        const DropdownMenuItem<String>(
                          value: null,
                          child: Text('ทุกระดับ'),
                        ),
                        ...levels.map(
                          (e) => DropdownMenuItem(value: e, child: Text(e)),
                        ),
                      ],
                      onChanged: (v) => update(() => level = v),
                    ),
                    Expanded(
                      child: filtered.isEmpty ? const Center(child: Text('ไม่พบพนักงานในระดับที่เลือก')) : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, thickness: .6),
                        itemBuilder: (context, index) {
                          final e = filtered[index];
                          return ListTile(
                            dense: true,
                            title: Text(
                              '${e['name']}${(e['nickname'] ?? '').isEmpty ? '' : ' (${e['nickname']})'}',
                              style: const TextStyle(
                                fontSize: LaooTypography.inputText,
                              ),
                            ),
                            subtitle: Text(
                              '${e['level'] ?? '-'}',
                            ),
                            onTap: () => Navigator.pop(
                              context,
                              (e['id'] as num).toInt(),
                            ),
                          );
                        },
                      ),
                    ),
                    const Divider(thickness: .6),
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('ยกเลิก'),
                ),
              ],
            );
          },
        ),
      );
      if(selected != null && mounted) {
        await _repository.saveManagerSupervisor((row['orgUnitId'] as num).toInt(),manager,selected);
        if(mounted) await _load();
      }
    } catch (error) {
      if (mounted)
        setState(() {
          _message = _error(error, 'โหลดรายชื่อผู้บังคับบัญชาไม่สำเร็จ');
          _messageIsError = true;
        });
    }
  }

  List<Widget> _groupBlocks(WorkspaceThemePreset preset) {
    final divisions = _rows.where((row) => row['unitType'] == 'DIV').toList();
    final departments = _rows.where((row) => row['unitType'] == 'DEP').toList();
    final used = <int>{};
    final blocks = <Widget>[];
    for (final division in divisions) {
      final divisionId = (division['orgUnitId'] as num).toInt();
      final children = departments
          .where(
            (department) =>
                (department['parentOrgUnitId'] as num?)?.toInt() == divisionId,
          )
          .toList();
      used.addAll(children.map((row) => (row['orgUnitId'] as num).toInt()));
      blocks.add(_groupBlock(division, departments, preset));
    }
    for (final department in departments) {
      final id = (department['orgUnitId'] as num).toInt();
      if (!used.contains(id)) {
        blocks.add(_groupBlock(department, const [], preset));
      }
    }
    return blocks;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<WorkspaceThemePreset>(
      valueListenable: workspaceThemeController,
      builder: (context, preset, _) => SupportWorkspaceShell(
        menuScope: WorkspaceMenuScope.company,
        pageTitle: _caption,
        activeMenu: '10007',
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(LaooLayout.cardMargin),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  WorkspaceSectionCard(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        WorkspacePageTitle(title: _caption, favoriteKey: '10007'),
                        OutlinedButton.icon(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => const SeniorSupervisorDialog(),
                          ),
                          icon: const Icon(Icons.account_tree_outlined),
                          label: const Text('ผู้บังคับบัญชาระดับสูง'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : ListView(
                            padding: EdgeInsets.zero,
                            children: _groupBlocks(preset),
                          ),
                  ),
                ],
              ),
            ),
            if (_message != null)
              Positioned(
                top: 12,
                right: 12,
                child: AutoDismissMessage(
                  message: _message!,
                  error: _messageIsError,
                  onClose: () => setState(() => _message = null),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
