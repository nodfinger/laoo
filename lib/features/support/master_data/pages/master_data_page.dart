import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:laoo_shared_admin_ui/laoo_shared_admin_ui.dart'
    show FilterHeightSync, filterActionHeightStyle;
import '../../../../core/widgets/combo_box_text.dart';
import '../../../../core/widgets/auto_dismiss_message.dart';
import '../../../../core/widgets/timed_snack_bar.dart';
import '../../../../core/widgets/pinned_data_table.dart';
import '../../../../core/api/api_client.dart';
import '../../../../core/widgets/list_display_preferences.dart';

import '../../../../app/theme/laoo_typography.dart';
import '../../../../app/theme/laoo_design_tokens.dart';
import '../../../../app/theme/workspace_theme_presets.dart';
import '../../../../core/company_setup/company_setup_controller.dart';
import '../data/master_data_api.dart';
import 'simple_master_search_dialog.dart';
import 'legal_document_items_dialog.dart';
import '../../../support/presentation/widgets/support_workspace_shell.dart';
import '../../../profile/data/user_profile_repository.dart';

class _UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final upper = newValue.text.toUpperCase();
    return newValue.copyWith(
      text: upper,
      selection: TextSelection.collapsed(offset: upper.length),
    );
  }
}

class MasterDataPage extends StatefulWidget {
  const MasterDataPage({
    super.key,
    required this.menuScope,
    this.embedded = false,
    this.masterGroupCode,
    this.menuCode = '05002',
    this.pageTitle,
    this.favoriteKey,
    this.activeMenu = 'masterData',
    this.showGroupFilter = false,
    this.api,
    this.onSelected,
    this.simpleWhenReadOnly = false,
  });

  final WorkspaceMenuScope menuScope;
  final bool embedded;
  final String? masterGroupCode;
  final String menuCode;
  final String? pageTitle;
  final String? favoriteKey;
  final String activeMenu;
  final bool showGroupFilter;
  final MasterDataApi? api;
  final ValueChanged<String>? onSelected;
  final bool simpleWhenReadOnly;

  @override
  State<MasterDataPage> createState() => _MasterDataPageState();
}

class _MasterGroup {
  const _MasterGroup(this.code, this.name);
  final String code;
  final String name;
}

class _MasterRow {
  _MasterRow({
    required this.code,
    required this.name,
    required this.seq,
    this.shortCode = '',
  });
  String code;
  String name;
  int seq;
  String shortCode;
}

class _MasterDataPageState extends State<MasterDataPage> {
  final _searchController = TextEditingController();
  late final MasterDataApi _api;
  final _profile = UserProfileRepository();
  final _displayApi = ApiClient();
  ListDisplayPreferences? _displayPreferences;
  final List<_MasterGroup> _groups = [];
  final Map<String, List<_MasterRow>> _rows = {};
  Map<String, dynamic>? _legalDocumentCounts;
  bool _loading = true;
  bool _canCreate = false;
  bool _canEdit = false;
  bool _canDelete = false;
  bool _actionsLoaded = false;
  bool _card = false;

  String _selectedGroup = '001';
  _MasterRow? _editing;
  bool _isAdding = false;
  String? _message;
  bool _messageError = false;
  int _currentPage = 0;
  String _appliedSearch = '';

  int get _pageSize => companySetupController.pageSize > 0
      ? companySetupController.pageSize
      : 50;

  _MasterGroup get _group =>
      _groups.firstWhere((item) => item.code == _selectedGroup);

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? MasterDataApi(menuCode: widget.menuCode);
    _selectedGroup = widget.masterGroupCode ?? '001';
    _loadActions();
    _load();
    _loadDefaultViewMode();
    if (widget.menuScope == WorkspaceMenuScope.company && !widget.embedded) {
      listDisplayPreferencesRevision.addListener(_loadDisplayPreferences);
      _loadDisplayPreferences();
    }
  }

  Future<void> _loadDisplayPreferences() async {
    try {
      final result = await _displayApi.get(
        '/api/user-list-display/${widget.menuCode}',
      );
      if (mounted && result is Map) {
        final value = Map<String, dynamic>.from(result);
        setState(
          () => _displayPreferences = value.isEmpty
              ? null
              : ListDisplayPreferences.fromJson(value),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _displayPreferences = null);
    }
  }

  Future<void> _loadDefaultViewMode() async {
    try {
      final profile = await _profile.get();
      if (mounted) {
        setState(
          () => _card =
              profile['defaultViewMode']?.toString().toUpperCase() == 'CARD',
        );
      }
    } catch (_) {}
  }

  Future<void> _loadActions() async {
    try {
      final permissions = await _api.actions();
      if (!mounted) return;
      setState(() {
        _canCreate =
            permissions['view'] == true && permissions['create'] == true;
        _canEdit = permissions['view'] == true && permissions['edit'] == true;
        _canDelete =
            permissions['view'] == true && permissions['delete'] == true;
      });
    } catch (_) {
      // A failure to load permissions must never grant editing rights.
    } finally {
      if (mounted) setState(() => _actionsLoaded = true);
    }
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _message = null;
      });
    }
    try {
      final groups = await _api.groups().timeout(const Duration(seconds: 10));
      if (groups.isEmpty) throw StateError('ไม่พบกลุ่มข้อมูล');
      final uniqueGroups = <String, _MasterGroup>{};
      for (final item in groups) {
        final code = item['code'].toString().trim();
        if (code.isEmpty) continue;
        uniqueGroups.putIfAbsent(
          code,
          () => _MasterGroup(code, item['name'].toString()),
        );
      }
      _groups
        ..clear()
        ..addAll(uniqueGroups.values);
      if (_groups.isEmpty) throw StateError('ไม่พบกลุ่มข้อมูลที่ใช้งานได้');
      if (widget.masterGroupCode != null &&
          !_groups.any((item) => item.code == _selectedGroup)) {
        throw StateError('ไม่พบกลุ่มข้อมูลที่ต้องการ');
      }
      _selectedGroup = _groups.any((item) => item.code == _selectedGroup)
          ? _selectedGroup
          : _groups.first.code;
      await _loadRows();
      if (widget.menuCode == '70003') await _loadLegalDocumentCounts();
      if (mounted) setState(() => _loading = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _groups.clear();
          _loading = false;
          _message =
              'ไม่สามารถโหลดกลุ่มข้อมูลที่เลือกได้ กรุณาตรวจสอบสิทธิ์และลองใหม่อีกครั้ง';
          _messageError = true;
        });
      }
    }
  }

  Future<void> _loadRows() async {
    final items = await _api.list(_selectedGroup);
    _rows[_selectedGroup] = items
        .map(
          (item) => _MasterRow(
            code: item['code'].toString(),
            name: item['name'].toString(),
            seq: (item['seq'] as num?)?.toInt() ?? 0,
            shortCode: item['shortCode']?.toString() ?? '',
          ),
        )
        .toList();
  }

  Future<void> _loadLegalDocumentCounts() async {
    try {
      final result = await _displayApi.get('/api/legal-document-items/counts');
      if (mounted)
        setState(
          () => _legalDocumentCounts = Map<String, dynamic>.from(result as Map),
        );
    } catch (_) {
      if (mounted) setState(() => _legalDocumentCounts = null);
    }
  }

  @override
  void dispose() {
    if (widget.menuScope == WorkspaceMenuScope.company && !widget.embedded) {
      listDisplayPreferencesRevision.removeListener(_loadDisplayPreferences);
    }
    _displayApi.dispose();
    _searchController.dispose();
    _api.dispose();
    super.dispose();
  }

  void _dismissMessage() {
    if (mounted) setState(() => _message = null);
  }

  List<_MasterRow> get _filteredRows {
    final term = _appliedSearch;
    final rows = [...(_rows[_selectedGroup] ?? const <_MasterRow>[])];
    final filtered = term.isEmpty
        ? rows
        : rows
              .where(
                (row) =>
                    row.code.toLowerCase().contains(term) ||
                    row.name.toLowerCase().contains(term) ||
                    row.shortCode.toLowerCase().contains(term),
              )
              .toList();
    final start = (_currentPage * _pageSize).clamp(0, filtered.length);
    final end = (start + _pageSize).clamp(0, filtered.length);
    return filtered.sublist(start, end);
  }

  int get _totalPages {
    final term = _appliedSearch;
    final count = (_rows[_selectedGroup] ?? const <_MasterRow>[])
        .where(
          (row) =>
              term.isEmpty ||
              row.code.toLowerCase().contains(term) ||
              row.name.toLowerCase().contains(term) ||
              row.shortCode.toLowerCase().contains(term),
        )
        .length;
    return count == 0 ? 1 : (count / _pageSize).ceil();
  }

  int get _filteredCount {
    final term = _appliedSearch;
    return (_rows[_selectedGroup] ?? const <_MasterRow>[])
        .where(
          (row) =>
              term.isEmpty ||
              row.code.toLowerCase().contains(term) ||
              row.name.toLowerCase().contains(term) ||
              row.shortCode.toLowerCase().contains(term),
        )
        .length;
  }

  void _applySearch() {
    setState(() {
      _appliedSearch = _searchController.text.trim().toLowerCase();
      _currentPage = 0;
    });
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _appliedSearch = '';
      _currentPage = 0;
    });
  }

  void _selectGroup(String? value) {
    if (value == null) return;
    setState(() {
      _selectedGroup = value;
      _searchController.clear();
      _appliedSearch = '';
      _editing = null;
      _currentPage = 0;
    });
    _loadRows()
        .then((_) {
          if (mounted) setState(() {});
        })
        .catchError((error) {
          if (mounted) {
            setState(() {
              _message = error.toString();
              _messageError = true;
            });
          }
        });
  }

  void _startAdd() {
    final next = ((_rows[_selectedGroup]?.length ?? 0) + 1).toString().padLeft(
      5,
      '0',
    );
    setState(() {
      _isAdding = true;
      _editing = _MasterRow(
        code: next,
        name: '',
        seq: (_rows[_selectedGroup]?.length ?? 0) + 1,
      );
    });
  }

  void _startEdit(_MasterRow row) => setState(() {
    _isAdding = false;
    _editing = row;
  });

  Future<void> _delete(_MasterRow row) async {
    final workspaceTheme = workspaceThemeController.value;
    final accent = workspaceTheme.primary;
    final error = Theme.of(context).colorScheme.error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LaooRadius.xs),
            side: BorderSide(color: error),
          ),
          title: Row(
            children: [
              Icon(Icons.delete_outline, color: error),
              const SizedBox(width: 12),
              Text(
                'ยืนยันการลบข้อมูล',
                style: LaooTypography.popupTitleStyle.copyWith(color: error),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: error.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(LaooRadius.xs),
                ),
                child: Text(
                  'ต้องการลบ ${row.name} หรือไม่?',
                  style: TextStyle(color: error),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'ข้อมูลที่ลบแล้วไม่สามารถเรียกคืนกลับมาได้',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const Divider(height: 24),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              style: TextButton.styleFrom(foregroundColor: accent),
              child: const Text('ยกเลิก'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              icon: const Icon(Icons.delete_outline),
              label: const Text('ลบ'),
            ),
          ],
        );
      },
    );
    if (ok != true) return;
    try {
      await _api.delete(_selectedGroup, row.code);
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = error.toString();
          _messageError = true;
        });
      }
      return;
    }
    setState(() {
      _rows[_selectedGroup]?.remove(row);
      if (_currentPage >= _totalPages) {
        _currentPage = (_totalPages - 1).clamp(0, _totalPages);
      }
      _message = 'ลบข้อมูล ${row.name} สำเร็จ';
      _messageError = false;
    });
  }

  Future<void> _save(_MasterRow row) async {
    final name = row.name.trim();
    String normalize(String value) =>
        value.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    final duplicate = (_rows[_selectedGroup] ?? const <_MasterRow>[]).any(
      (item) => item != row && normalize(item.name) == normalize(name),
    );
    if (name.isEmpty || duplicate) {
      setState(() {
        _message = name.isEmpty ? 'กรุณาระบุ Name' : 'Name ซ้ำกับข้อมูลเดิม';
        _messageError = true;
      });
      throw StateError(name.isEmpty ? 'กรุณาระบุชื่อ' : 'ชื่อซ้ำกับข้อมูลเดิม');
    }
    final adding = !(_rows[_selectedGroup] ?? const <_MasterRow>[]).contains(
      row,
    );
    try {
      final body = {
        'code': row.code,
        'name': name,
        'seq': row.seq,
        'shortCode': row.shortCode.trim(),
      };
      if ((_rows[_selectedGroup] ?? const <_MasterRow>[]).contains(row)) {
        await _api.update(_selectedGroup, row.code, body);
      } else {
        await _api.create(_selectedGroup, body);
      }
      await _loadRows();
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = error.toString();
          _messageError = true;
        });
      }
      rethrow;
    }
    if (!mounted) return;
    setState(() {
      if (adding) {
        final next = ((_rows[_selectedGroup]?.length ?? 0) + 1)
            .toString()
            .padLeft(5, '0');
        _isAdding = true;
        _editing = _MasterRow(
          code: next,
          name: '',
          seq: (_rows[_selectedGroup]?.length ?? 0) + 1,
        );
      } else {
        _editing = widget.menuCode == '70003' ? null : row;
        _isAdding = false;
      }
      _message = 'บันทึกข้อมูลกลุ่ม${_group.name}สำเร็จ';
      _messageError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || (widget.simpleWhenReadOnly && !_actionsLoaded)) {
      return _wrapWorkspace(
        menuScope: widget.menuScope,
        pageTitle: widget.pageTitle ?? 'รหัสพื้นฐาน',
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_groups.isEmpty) {
      return _wrapWorkspace(
        menuScope: widget.menuScope,
        pageTitle: widget.pageTitle ?? 'รหัสพื้นฐาน',
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                color: Theme.of(context).colorScheme.error,
                size: 40,
              ),
              const SizedBox(height: 12),
              Text(
                _message ?? 'ไม่สามารถโหลดกลุ่มข้อมูลได้',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('ลองใหม่'),
              ),
            ],
          ),
        ),
      );
    }
    if (widget.simpleWhenReadOnly &&
        widget.onSelected != null &&
        !_canCreate &&
        !_canEdit &&
        !_canDelete) {
      final term = _searchController.text.trim().toLowerCase();
      final rows = (_rows[_selectedGroup] ?? const <_MasterRow>[])
          .where(
            (row) =>
                row.name.toLowerCase().contains(term) ||
                row.code.toLowerCase().contains(term) ||
                row.shortCode.toLowerCase().contains(term),
          )
          .toList();
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _searchController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'ค้นหา',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: Text('ไม่พบข้อมูล'))
                : ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) => ListTile(
                      title: Text(rows[index].name),
                      onTap: () => widget.onSelected!(rows[index].code),
                    ),
                  ),
          ),
        ],
      );
    }
    final editing = _editing;
    return _wrapWorkspace(
      menuScope: widget.menuScope,
      pageTitle: widget.pageTitle ?? 'รหัสพื้นฐาน > ${_group.name}',
      child: Stack(
        children: [
          _buildList(context),
          if (editing != null) ...[
            Positioned.fill(
              child: ModalBarrier(
                dismissible: false,
                color: Theme.of(
                  context,
                ).colorScheme.scrim.withValues(alpha: .54),
              ),
            ),
            Positioned.fill(child: _buildForm(context, editing)),
          ],
          if (_message != null)
            Positioned(
              top: 12,
              right: 24,
              child: AutoDismissMessage(
                key: ValueKey(_message),
                message: _message!,
                error: _messageError,
                onClose: _dismissMessage,
              ),
            ),
        ],
      ),
    );
  }

  Widget _wrapWorkspace({
    required WorkspaceMenuScope menuScope,
    required String pageTitle,
    required Widget child,
  }) {
    if (widget.embedded) return child;
    return SupportWorkspaceShell(
      menuScope: menuScope,
      pageTitle: pageTitle,
      activeMenu: widget.activeMenu,
      child: child,
    );
  }

  Widget _buildList(BuildContext context) {
    final theme = Theme.of(context);
    final workspaceTheme = workspaceThemeController.value;
    final accent = workspaceTheme.primary;
    final preferences = _displayPreferences ?? const ListDisplayPreferences();
    final displayFields = preferences
        .resolve(masterDataDisplayFields)
        .where(preferences.isVisible)
        .toList();
    const actionColumn = DataColumn(
      label: SizedBox(
        width: 100,
        child: Padding(
          padding: EdgeInsets.only(left: 12),
          child: Align(alignment: Alignment.centerLeft, child: Text('Action')),
        ),
      ),
    );
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Padding(
        padding: const EdgeInsets.all(LaooLayout.cardMargin),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              color: workspaceTheme.surface,
              elevation: 0,
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LaooRadius.xs),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 600;
                    final title = WorkspacePageTitle(
                      title: widget.pageTitle ?? 'รหัสพื้นฐาน > ${_group.name}',
                      favoriteKey: widget.favoriteKey ?? widget.menuCode,
                    );
                    final addButton = _canCreate
                        ? FilledButton.icon(
                            onPressed: _startAdd,
                            icon: const Icon(Icons.add),
                            label: const Text('เพิ่ม'),
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: theme.colorScheme.onPrimary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  LaooRadius.xs,
                                ),
                              ),
                              minimumSize: const Size(
                                100,
                                LaooTypography.buttonHeight,
                              ),
                              alignment: Alignment.center,
                            ),
                          )
                        : null;

                    if (compact) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: title),
                          if (addButton != null) ...[
                            const SizedBox(width: 10),
                            addButton,
                          ],
                        ],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(child: title),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(LaooRadius.xs),
                            color: accent.withValues(alpha: .10),
                          ),
                          child: SizedBox.square(
                            dimension: LaooTypography.buttonHeight,
                            child: IconButton(
                              tooltip: _card ? 'แสดงแบบรายการ' : 'แสดงแบบการ์ด',
                              color: accent,
                              style: IconButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    LaooRadius.xs,
                                  ),
                                ),
                              ),
                              onPressed: () => setState(() => _card = !_card),
                              icon: Icon(
                                _card
                                    ? Icons.view_list_outlined
                                    : Icons.grid_view_outlined,
                              ),
                            ),
                          ),
                        ),
                        if (addButton != null) ...[
                          const SizedBox(width: 8),
                          addButton,
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              color: workspaceTheme.surface,
              elevation: 0,
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LaooRadius.xs),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: LayoutBuilder(
                  builder: (context, constraints) => FilterHeightSync(
                    builder: (context, searchKey, height) {
                      final compact =
                          constraints.maxWidth <
                          (widget.masterGroupCode == null ||
                                  widget.showGroupFilter
                              ? 850
                              : 600);
                      final search = TextField(
                        key: searchKey,
                        controller: _searchController,
                        onSubmitted: (_) => _applySearch(),
                        decoration: InputDecoration(
                          prefixIcon: Icon(Icons.search, color: accent),
                          labelText: 'ค้นหารหัสหรือชื่อ',
                          floatingLabelStyle: TextStyle(
                            color: accent,
                            fontSize:
                                LaooTypography.materialFloatingLabelSource,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(LaooRadius.xs),
                            borderSide: BorderSide(
                              color: workspaceTheme.border,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(LaooRadius.xs),
                            borderSide: BorderSide(color: accent, width: 1.5),
                          ),
                        ),
                      );
                      final group = Semantics(
                        button: true,
                        enabled:
                            widget.masterGroupCode == null ||
                            widget.showGroupFilter,
                        label: 'ค้นหากลุ่มข้อมูล',
                        child: InkWell(
                          onTap:
                              widget.masterGroupCode == null ||
                                  widget.showGroupFilter
                              ? () async {
                                  final selected = await showDialog<String>(
                                    context: context,
                                    builder: (_) => SimpleMasterSearchDialog(
                                      title: 'กลุ่มข้อมูล',
                                      rows: _groups
                                          .map(
                                            (item) => <String, dynamic>{
                                              'code': item.code,
                                              'name': item.name,
                                            },
                                          )
                                          .toList(),
                                    ),
                                  );
                                  if (selected != null && mounted) {
                                    _selectGroup(selected);
                                  }
                                }
                              : null,
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: 'กลุ่มข้อมูล',
                              enabled:
                                  widget.masterGroupCode == null ||
                                  widget.showGroupFilter,
                              suffixIcon: const Icon(Icons.search),
                            ),
                            child: LaooComboBoxText(_group.name),
                          ),
                        ),
                      );
                      final searchButton = SizedBox(
                        height: widget.menuCode == '70003' ? 46 : null,
                        child: FilledButton.icon(
                          onPressed: _applySearch,
                          icon: const Icon(Icons.search),
                          label: const Text('ค้นหา'),
                          style:
                              FilledButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: theme.colorScheme.onPrimary,
                              ).merge(
                                widget.menuCode == '70003'
                                    ? const ButtonStyle(
                                        minimumSize: WidgetStatePropertyAll(
                                          Size(0, 46),
                                        ),
                                        maximumSize: WidgetStatePropertyAll(
                                          Size(double.infinity, 46),
                                        ),
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      )
                                    : filterActionHeightStyle(height),
                              ),
                        ),
                      );
                      final clearButton = SizedBox(
                        height: widget.menuCode == '70003' ? 46 : null,
                        child: OutlinedButton.icon(
                          onPressed: _clearFilters,
                          icon: const Icon(Icons.filter_alt_off_outlined),
                          label: const Text('ล้าง Filter'),
                          style:
                              OutlinedButton.styleFrom(
                                foregroundColor: accent,
                                side: BorderSide(color: accent),
                              ).merge(
                                widget.menuCode == '70003'
                                    ? const ButtonStyle(
                                        minimumSize: WidgetStatePropertyAll(
                                          Size(0, 46),
                                        ),
                                        maximumSize: WidgetStatePropertyAll(
                                          Size(double.infinity, 46),
                                        ),
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      )
                                    : filterActionHeightStyle(height),
                              ),
                        ),
                      );
                      if (compact) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (widget.masterGroupCode == null ||
                                widget.showGroupFilter) ...[
                              group,
                              const SizedBox(height: 8),
                            ],
                            search,
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(child: searchButton),
                                const SizedBox(width: 8),
                                Expanded(child: clearButton),
                              ],
                            ),
                          ],
                        );
                      }

                      return Row(
                        children: [
                          if (widget.masterGroupCode == null ||
                              widget.showGroupFilter) ...[
                            SizedBox(width: 280, child: group),
                            const SizedBox(width: 8),
                          ],
                          SizedBox(width: 280, child: search),
                          const SizedBox(width: 8),
                          searchButton,
                          const SizedBox(width: 8),
                          clearButton,
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (_card || constraints.maxWidth < 600) {
                    return SingleChildScrollView(
                      child: _buildMobileCards(context),
                    );
                  }

                  return Card(
                    color: workspaceTheme.surface,
                    surfaceTintColor: workspaceTheme.surface,
                    margin: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(LaooRadius.xs),
                      side: BorderSide.none,
                    ),
                    elevation: 0,
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.all(LaooLayout.cardPadding),
                      child: PinnedDataTable(
                        showCheckboxColumn: false,
                        horizontalMargin: 8,
                        columnSpacing: 20,
                        headingRowHeight: 56,
                        maxBodyHeight:
                            (constraints.maxHeight -
                                    56 -
                                    2 * LaooLayout.cardPadding)
                                .clamp(0.0, double.infinity),
                        dataRowMinHeight: 48,
                        dataRowMaxHeight: 56,
                        dividerThickness: .6,
                        headingRowColor: WidgetStatePropertyAll(
                          accent.withValues(alpha: .12),
                        ),
                        headingTextStyle: TextStyle(
                          fontSize: LaooTypography.tableHeader,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                        dataTextStyle: TextStyle(
                          fontSize: LaooTypography.tableBody,
                          color: theme.colorScheme.onSurface,
                        ),
                        columns: [
                          LaooTableColumns.id,
                          if (!preferences.actionOnRight) actionColumn,
                          for (final field in displayFields)
                            DataColumn(label: Text(field.label)),
                          if (preferences.actionOnRight) actionColumn,
                        ],
                        rows: _filteredRows.asMap().entries.map((entry) {
                          final row = entry.value;
                          return DataRow(
                            onSelectChanged: widget.onSelected == null
                                ? null
                                : (_) => widget.onSelected!(row.code),
                            cells: [
                              DataCell(
                                Text(
                                  '${(_currentPage * _pageSize) + entry.key + 1}',
                                ),
                              ),
                              if (!preferences.actionOnRight)
                                DataCell(
                                  SizedBox(
                                    width: widget.menuCode == '70003'
                                        ? 200
                                        : 100,
                                    child: _rowActions(context, row),
                                  ),
                                ),
                              for (final field in displayFields)
                                DataCell(Text(_fieldValue(field.key, row))),
                              if (preferences.actionOnRight)
                                DataCell(
                                  SizedBox(
                                    width: widget.menuCode == '70003'
                                        ? 200
                                        : 100,
                                    child: _rowActions(context, row),
                                  ),
                                ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Card(
              color: workspaceTheme.surface,
              elevation: 0,
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LaooRadius.xs),
              ),
              child: SizedBox(
                height: LaooLayout.paginationCardHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _PaginationBar(
                      page: _currentPage,
                      totalPages: _totalPages,
                      totalItems: _filteredCount,
                      pageSize: _pageSize,
                      onChanged: (page) => setState(() => _currentPage = page),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _fieldValue(String key, _MasterRow row) => switch (key) {
    'name' => row.name,
    'sequence' => '${row.seq}',
    'shortCode' => row.shortCode,
    _ => '',
  };

  Widget _rowActions(BuildContext context, _MasterRow row) {
    final accent = workspaceThemeController.value.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        if (_canEdit)
          IconButton(
            tooltip: 'แก้ไข',
            onPressed: () => _startEdit(row),
            icon: Icon(Icons.edit_outlined, color: accent),
          ),
        if (widget.embedded && !_canEdit)
          const IconButton(
            onPressed: null,
            tooltip: 'ไม่มีสิทธิ์แก้ไข',
            icon: Icon(Icons.lock_outline),
          ),
        if (_canDelete)
          IconButton(
            tooltip: 'ลบ',
            onPressed: () => _delete(row),
            icon: Icon(
              Icons.delete_outline,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        if (widget.embedded && !_canDelete)
          const IconButton(
            onPressed: null,
            tooltip: 'ไม่มีสิทธิ์ลบ',
            icon: Icon(Icons.lock_outline),
          ),
        if (widget.menuCode == '70003') ...[
          IconButton(
            tooltip: 'รายการเอกสาร',
            onPressed: () async {
              await showDialog<void>(
                context: context,
                builder: (_) => LegalDocumentItemsDialog(
                  groupCode: row.code,
                  groupName: row.name,
                  canCreate: _canCreate,
                  canEdit: _canEdit,
                  canDelete: _canDelete,
                ),
              );
              if (mounted) await _loadLegalDocumentCounts();
            },
            icon: Icon(Icons.note_add_outlined, color: accent),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              _legalDocumentCounts == null
                  ? '—'
                  : '${_legalDocumentCounts![row.code] ?? 0}',
              style: TextStyle(color: accent),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMobileCards(BuildContext context) {
    final theme = Theme.of(context);
    final workspaceTheme = workspaceThemeController.value;
    final preferences = _displayPreferences ?? const ListDisplayPreferences();
    final fields = preferences
        .resolve(masterDataDisplayFields)
        .where(preferences.isVisible)
        .toList();
    final actionsRight = _displayPreferences?.actionOnRight ?? true;
    final rows = _filteredRows;
    if (rows.isEmpty) {
      return Card(
        margin: EdgeInsets.zero,
        color: workspaceTheme.surface,
        elevation: 0,
        surfaceTintColor: workspaceTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LaooRadius.xs),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Text(
              'ไม่พบข้อมูล',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ),
      );
    }

    return Column(
      children: rows.asMap().entries.map((entry) {
        final row = entry.value;
        final number = (_currentPage * _pageSize) + entry.key + 1;
        return Card(
          margin: EdgeInsets.only(bottom: entry.key == rows.length - 1 ? 0 : 8),
          color: workspaceTheme.surface,
          elevation: 0,
          surfaceTintColor: workspaceTheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LaooRadius.xs),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onSelected == null
                ? null
                : () => widget.onSelected!(row.code),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!actionsRight) _rowActions(context, row),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final field in fields)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              field.key == 'name'
                                  ? _fieldValue(field.key, row)
                                  : '${field.label}: ${_fieldValue(field.key, row)}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: field.key == 'name'
                                    ? workspaceTheme.primary
                                    : theme.colorScheme.onSurface,
                                fontSize: LaooTypography.tableBody,
                                fontWeight: field.key == 'name'
                                    ? FontWeight.w700
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        Text(
                          'ID $number',
                          style: const TextStyle(
                            fontSize: LaooTypography.tableBody,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (actionsRight) _rowActions(context, row),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildForm(BuildContext context, _MasterRow row) {
    return _MasterDataForm(
      row: row,
      pageTitle: widget.pageTitle ?? 'รหัสพื้นฐาน',
      groupName: _group.name,
      isAdding: _isAdding,
      message: _message,
      messageError: _messageError,
      onDismissMessage: _dismissMessage,
      onCancel: () => setState(() => _editing = null),
      onSave: () => _save(row),
      canSave: _isAdding ? _canCreate : _canEdit,
    );
  }
}

class _PaginationBar extends StatelessWidget {
  const _PaginationBar({
    required this.page,
    required this.totalPages,
    required this.totalItems,
    required this.pageSize,
    required this.onChanged,
  });

  final int page;
  final int totalPages;
  final int totalItems;
  final int pageSize;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final start = totalItems == 0 ? 0 : page * pageSize + 1;
    final end = totalItems == 0
        ? 0
        : (start + pageSize - 1).clamp(0, totalItems);
    return Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _arrowButton(
          context,
          Icons.chevron_left_rounded,
          page > 0 ? () => onChanged(page - 1) : null,
        ),
        _pageButton(context, page, page),
        _arrowButton(
          context,
          Icons.chevron_right_rounded,
          page + 1 < totalPages ? () => onChanged(page + 1) : null,
        ),
        const SizedBox(width: 6),
        Text(
          '$start-$end จาก $totalItems',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: LaooTypography.tableBody,
          ),
        ),
      ],
    );
  }

  Widget _arrowButton(
    BuildContext context,
    IconData icon,
    VoidCallback? onPressed,
  ) {
    final workspaceTheme = workspaceThemeController.value;
    final enabled = onPressed != null;
    return SizedBox(
      width: LaooLayout.paginationButtonSize,
      height: LaooLayout.paginationButtonSize,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          foregroundColor: enabled
              ? Theme.of(context).colorScheme.onPrimary
              : Colors.grey.shade600,
          disabledForegroundColor: Colors.grey.shade600,
          backgroundColor: enabled
              ? workspaceTheme.primary
              : Colors.grey.shade300,
          disabledBackgroundColor: Colors.grey.shade300,
          side: BorderSide.none,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(LaooRadius.xs)),
          ),
        ),
        child: Icon(icon, size: 22),
      ),
    );
  }

  Widget _pageButton(BuildContext context, int index, int currentPage) {
    final workspaceTheme = workspaceThemeController.value;
    final current = index == currentPage;
    return SizedBox(
      width: LaooLayout.paginationButtonSize,
      height: LaooLayout.paginationButtonSize,
      child: current
          ? FilledButton(
              onPressed: () {},
              style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                backgroundColor: workspaceTheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(LaooRadius.xs),
                  ),
                ),
              ),
              child: Text('${index + 1}'),
            )
          : OutlinedButton(
              onPressed: () => onChanged(index),
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                foregroundColor: workspaceTheme.primary,
                side: BorderSide(color: workspaceTheme.primary),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(LaooRadius.xs),
                  ),
                ),
              ),
              child: Text('${index + 1}'),
            ),
    );
  }
}

class _MasterDataForm extends StatefulWidget {
  const _MasterDataForm({
    required this.row,
    required this.pageTitle,
    required this.groupName,
    required this.isAdding,
    this.message,
    this.messageError = false,
    required this.onDismissMessage,
    required this.onCancel,
    required this.onSave,
    required this.canSave,
  });
  final _MasterRow row;
  final String pageTitle;
  final String groupName;
  final bool isAdding;
  final String? message;
  final bool messageError;
  final VoidCallback onDismissMessage;
  final VoidCallback onCancel;
  final Future<void> Function() onSave;
  final bool canSave;

  @override
  State<_MasterDataForm> createState() => _MasterDataFormState();
}

class _MasterDataFormState extends State<_MasterDataForm> {
  late final TextEditingController _name;
  late final TextEditingController _seq;
  late final TextEditingController _shortCode;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.row.name);
    _seq = TextEditingController(text: '${widget.row.seq}');
    _shortCode = TextEditingController(text: widget.row.shortCode);
    widget.row.name = _name.text;
    widget.row.seq = int.tryParse(_seq.text) ?? 1;
    widget.row.shortCode = _shortCode.text;
  }

  @override
  void dispose() {
    _name.dispose();
    _seq.dispose();
    _shortCode.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _MasterDataForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.row != widget.row) {
      _name.text = widget.row.name;
      _seq.text = '${widget.row.seq}';
      _shortCode.text = widget.row.shortCode;
    }
  }

  Future<void> _sync() async {
    if (_name.text.trim().isEmpty) {
      showTimedSnackBar(context, message: 'กรุณาระบุชื่อ', error: true);
      return;
    }
    widget.row.name = _name.text;
    widget.row.seq = int.tryParse(_seq.text) ?? 1;
    final normalizedShortCode = _shortCode.text.trim().toUpperCase();
    _shortCode.value = _shortCode.value.copyWith(
      text: normalizedShortCode,
      selection: TextSelection.collapsed(offset: normalizedShortCode.length),
    );
    widget.row.shortCode = normalizedShortCode;
    setState(() => _saving = true);
    try {
      await widget.onSave();
    } catch (error) {
      if (mounted) {
        showTimedSnackBar(context, message: error.toString(), error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspaceTheme = workspaceThemeController.value;
    final primary = workspaceTheme.primary;
    final actionStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(
        Size(0, LaooTypography.buttonHeight),
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 16),
      ),
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(LaooRadius.xs)),
        ),
      ),
    );
    return Center(
      child: Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(LaooLayout.dialogInsetPadding),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(LaooRadius.xs)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(LaooLayout.cardPadding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: LaooLayout.popupHeaderMinHeight,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.edit_outlined, color: primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${widget.pageTitle} > ${widget.groupName} > ${widget.isAdding ? 'เพิ่ม' : 'แก้ไข'}',
                          style: LaooTypography.popupTitleStyle,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Divider(height: 1, color: workspaceTheme.border),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Form(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: _name,
                            style: const TextStyle(
                              fontSize: LaooTypography.inputText,
                            ),
                            decoration: _inputDecoration(context, 'ชื่อ *'),
                          ),
                          const SizedBox(height: LaooLayout.popupFieldSpacing),
                          TextFormField(
                            controller: _seq,
                            style: const TextStyle(
                              fontSize: LaooTypography.inputText,
                            ),
                            keyboardType: TextInputType.number,
                            decoration: _inputDecoration(
                              context,
                              'ลำดับแสดงข้อมูล',
                            ),
                          ),
                          const SizedBox(height: LaooLayout.popupFieldSpacing),
                          TextFormField(
                            controller: _shortCode,
                            style: const TextStyle(
                              fontSize: LaooTypography.inputText,
                            ),
                            inputFormatters: [_UpperCaseTextFormatter()],
                            decoration: _inputDecoration(context, 'รหัสย่อ'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: workspaceTheme.border),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      style: actionStyle.merge(
                        OutlinedButton.styleFrom(foregroundColor: primary),
                      ),
                      onPressed: _saving ? null : widget.onCancel,
                      icon: const Icon(Icons.close),
                      label: const Text('ยกเลิก'),
                    ),
                    const SizedBox(width: 8),
                    if (widget.canSave)
                      FilledButton.icon(
                        style: actionStyle.merge(
                          FilledButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                          ),
                        ),
                        onPressed: _saving ? null : _sync,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(_saving ? 'กำลังบันทึก...' : 'บันทึก'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(BuildContext context, String labelText) {
    final workspaceTheme = workspaceThemeController.value;
    final primary = workspaceTheme.primary;
    final error = Theme.of(context).colorScheme.error;
    OutlineInputBorder border(Color color, {double width = 1}) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(LaooRadius.xs),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      labelText: labelText,
      // Flutter scales outlined floating labels to 75% while painting.
      // The shared source token keeps the visible label at 14px.
      floatingLabelStyle: TextStyle(
        color: primary,
        fontSize: LaooTypography.materialFloatingLabelSource,
      ),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: border(workspaceTheme.border),
      enabledBorder: border(workspaceTheme.border),
      focusedBorder: border(primary, width: 1.5),
      errorBorder: border(error),
      focusedErrorBorder: border(error, width: 1.5),
    );
  }
}
