import 'package:flutter/material.dart';
import 'package:laoo_shared_admin/laoo_shared_admin.dart';
import 'package:laoo_shared_admin_ui/laoo_shared_admin_ui.dart';

import '../../../../app/theme/laoo_design_tokens.dart';
import '../../../../app/theme/laoo_typography.dart';
import '../../../../core/api/api_client.dart';
import '../../../../core/api/api_exception.dart';
import '../../../../core/auth/app_auth_controller.dart';
import '../../../../core/navigation/navigation_menu_repository.dart';
import '../../../../core/widgets/auto_dismiss_message.dart';
import '../../presentation/widgets/support_workspace_shell.dart';
import '../data/organization_repository.dart' as local;
import '../data/organization_supervisor_repository.dart';
import '../../employee/data/employee_repository.dart' as employee_data;
import 'senior_supervisor_dialog.dart';

class OrganizationStructurePage extends StatefulWidget {
  const OrganizationStructurePage({super.key});

  @override
  State<OrganizationStructurePage> createState() =>
      _OrganizationStructurePageState();
}

class _OrganizationStructurePageState extends State<OrganizationStructurePage> {
  late final ApiClient _api;
  late final LaooOwnerScope _scope;
  late final ScreenContract _contract;
  late final local.OrganizationRepository _repository;
  String _caption = 'โครงสร้างองค์กร';

  @override
  void initState() {
    super.initState();
    _api = ApiClient();
    _scope = appAuthController.isPartnerUser
        ? LaooOwnerScope.partner
        : appAuthController.isCompanyUser
        ? LaooOwnerScope.company
        : LaooOwnerScope.support;
    _contract = OrganizationScreenContracts.forScope(_scope);
    _repository = local.OrganizationRepository(scope: _scope, api: _api);
    _resolveCaption();
  }

  Future<void> _resolveCaption() async {
    try {
      final caption = await NavigationMenuRepository(apiClient: _api)
          .resolveMenuName(
            menuCode: _contract.menuCode,
            routeName: _contract.routeName,
            fallback: _caption,
          );
      if (mounted) setState(() => _caption = caption);
    } catch (_) {}
  }

  WorkspaceMenuScope get _menuScope => switch (_scope) {
    LaooOwnerScope.support => WorkspaceMenuScope.support,
    LaooOwnerScope.partner => WorkspaceMenuScope.partner,
    LaooOwnerScope.company => WorkspaceMenuScope.company,
  };

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SupportWorkspaceShell(
      pageTitle: _caption,
      activeMenu: _contract.menuCode,
      menuScope: _menuScope,
      child: OrganizationStructureWorkspace(
        caption: _caption,
        repository: _repository,
        errorText: (error) =>
            error is ApiException ? error.message : error.toString(),
        screenType: _contract.screenType,
        inputTextStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.inputText,
        ),
        inputLabelStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.inputLabel,
        ),
        floatingLabelStyle: const TextStyle(
          fontFamily: LaooTypography.fontFamily,
          fontFamilyFallback: LaooTypography.fontFallback,
          fontSize: LaooTypography.materialFloatingLabelSource,
        ),
        seniorButton: _scope == LaooOwnerScope.company
            ? OutlinedButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const SeniorSupervisorDialog(),
                ),
                icon: const Icon(Icons.account_tree_outlined),
                label: const Text('ผู้บังคับบัญชาระดับสูง'),
              )
            : null,
        supervisorBuilder: _scope == LaooOwnerScope.company
            ? (context, division, departments) =>
                  _Supervisors(division: division, departments: departments)
            : null,
        titleBuilder: (context, title, showFavorite) => WorkspacePageTitle(
          title: title,
          favoriteKey: showFavorite ? _contract.menuCode : null,
        ),
        messageBuilder: (context, message, error, onClose) =>
            AutoDismissMessage(
              key: ValueKey((message, error)),
              message: message,
              error: error,
              onClose: onClose,
            ),
        tokens: const SharedAdminUiTokens(
          contentMargin: EdgeInsets.all(LaooLayout.cardMargin),
          cardPadding: EdgeInsets.all(LaooLayout.cardPadding),
          cardSpacing: LaooLayout.cardSpacing,
          itemSpacing: 6,
          radius: LaooRadius.xs,
          compactBreakpoint: 900,
          paginationHeight: LaooLayout.paginationCardHeight,
          captionStyle: TextStyle(
            fontFamily: LaooTypography.fontFamily,
            fontFamilyFallback: LaooTypography.fontFallback,
            fontSize: LaooTypography.workspaceCaption,
            height: LaooTypography.titleLineHeight,
            fontWeight: LaooTypography.workspaceCaptionWeight,
            color: Colors.black,
          ),
        ),
      ),
    );
  }
}

class _Supervisors extends StatefulWidget {
  const _Supervisors({required this.division, required this.departments});
  final int? division;
  final List<OrganizationUnitRecord> departments;
  @override
  State<_Supervisors> createState() => _SupervisorsState();
}

class _SupervisorsState extends State<_Supervisors> {
  final repository = OrganizationSupervisorRepository();
  final employees = employee_data.EmployeeRepository(
    scope: employee_data.EmployeeOwnerScope.company,
  );
  late Future<void> future;
  List<Map<String, dynamic>> rows = [], people = [];
  final selected = <int, int>{}, changed = <int>{};
  bool saving = false;

  @override
  void initState() {
    super.initState();
    future = load();
  }

  @override
  void didUpdateWidget(covariant _Supervisors old) {
    super.didUpdateWidget(old);
    if (old.division != widget.division) {
      changed.clear();
      selected.clear();
      future = load();
    }
  }

  Future<void> load() async {
    final result = await Future.wait([
      repository.list(),
      employees.list(isActive: true, page: 1, pageSize: 500),
    ]);
    rows = List<Map<String, dynamic>>.from(result[0] as List);
    people = (result[1] as employee_data.EmployeeListResult).items
        .map((e) => e.toJson())
        .toList();
    for (final row in rows) {
      final id = (row['orgUnitId'] as num).toInt();
      if (!changed.contains(id) && row['employeeId'] != null)
        selected[id] = (row['employeeId'] as num).toInt();
    }
  }

  Future<void> save() async {
    setState(() => saving = true);
    try {
      for (final id in changed.toList()) {
        final row = rows.firstWhere((r) => r['orgUnitId'] == id);
        await repository.save(
          id,
          selected[id]!,
          row['unitType'] == 'DIV' ? 'DIVISION_MANAGER' : 'DEPARTMENT_HEAD',
        );
        changed.remove(id);
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('บันทึกผู้บังคับบัญชาแล้ว')),
        );
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('บันทึกไม่สำเร็จ กรุณาตรวจสอบสิทธิ์และลองใหม่'),
          ),
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done)
        return const LinearProgressIndicator();
      if (snapshot.hasError)
        return const Padding(
          padding: EdgeInsets.all(12),
          child: Text('ไม่สามารถโหลดข้อมูลผู้บังคับบัญชา กรุณาตรวจสอบสิทธิ์'),
        );
      final visible = rows
          .where(
            (row) =>
                row['orgUnitId'] == widget.division ||
                widget.departments.any((d) => d.orgUnitId == row['orgUnitId']),
          )
          .toList();
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 340),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final row in visible)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            row['unitType'] == 'DIV'
                                ? 'ผู้จัดการฝ่าย'
                                : 'หัวหน้าแผนก · ${row['nameTh']}',
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 250,
                          child: DropdownButtonFormField<int>(
                            isExpanded: true,
                            initialValue:
                                selected[(row['orgUnitId'] as num).toInt()],
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            hint: const Text('ยังไม่กำหนด'),
                            items: people
                                .where(
                                  (e) =>
                                      (row['unitType'] == 'DIV'
                                              ? e['divisionOrgUnitId']
                                              : e['departmentOrgUnitId']) ==
                                          row['orgUnitId'] ||
                                      e['employeeId'] ==
                                          selected[(row['orgUnitId'] as num)
                                              .toInt()],
                                )
                                .map(
                                  (e) => DropdownMenuItem<int>(
                                    value: (e['employeeId'] as num).toInt(),
                                    child: Text(
                                      '${e['fullName']}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: saving
                                ? null
                                : (value) {
                                    if (value != null)
                                      setState(() {
                                        final id = (row['orgUnitId'] as num)
                                            .toInt();
                                        selected[id] = value;
                                        changed.add(id);
                                      });
                                  },
                          ),
                        ),
                      ],
                    ),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: saving || changed.isEmpty ? null : save,
                    child: const Text('บันทึกผู้บังคับบัญชา'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
