import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:laoo_shared_workspace_ui/laoo_shared_workspace_ui.dart'
    show DocumentWorkflowDialog;
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'travel_approval_detail_dialog.dart';
import 'purchase_approval_detail_dialog.dart';

import '../../../../core/api/api_client.dart';
import '../../../../core/api/api_exception.dart';
import '../../../../core/auth/auth_session.dart';
import '../../../../core/company_setup/company_date_formatter.dart';
import '../../../../core/company_setup/company_setup_controller.dart';
import '../../../../core/favorites/user_favorite_repository.dart';
import '../../../../core/navigation/navigation_menu_repository.dart';
import '../../../../core/navigation/navigation_menu.dart';
import '../../../../core/navigation/navigation_icon_resolver.dart';
import '../../../../core/notifications/notification_revision.dart';
import '../../../../core/widgets/timed_snack_bar.dart';
import '../../../../app/router/app_menu_route_registry.dart';
import '../../../support/presentation/widgets/support_workspace_shell.dart'
    show supportFavoriteRefresh;
import '../../../profile/pages/user_profile_dialog.dart'
    show userProfileAvatarNotifier;

/// The company home uses only data the current user may access.
class MyWorkspaceDashboard extends StatefulWidget {
  const MyWorkspaceDashboard({super.key, required this.session, this.api});

  final AuthSession session;
  final ApiClient? api;

  @override
  State<MyWorkspaceDashboard> createState() => _MyWorkspaceDashboardState();
}

class _MyWorkspaceDashboardState extends State<MyWorkspaceDashboard> {
  late final _api = widget.api ?? ApiClient();
  late final _preferences = SharedPreferencesAsync();
  List<String> _order = ['shortcuts', 'notifications', 'tasks'];
  List<UserFavorite> _favorites = [];
  List<String> _shortcutOrder = [];
  bool _favoritesLoading = true;
  bool _favoritesError = false;
  final Set<String> _hidden = {};
  final Set<String> _dismissedAnnouncements = {};
  List<Map<String, dynamic>> _personal = [];
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _externalServices = [];
  List<Map<String, dynamic>> _taskNotifications = [];
  bool _announcementDisplay = false;
  bool _approvalHomeDisplay = false;
  Timer? _notificationRefresh;
  List<Map<String, dynamic>> _projectTasks = [];
  List<Map<String, dynamic>> _approvals = [];
  List<Map<String, dynamic>> _purchaseApprovals = [];
  bool _purchaseApprovalError = false;
  bool _approvalLoading = true;
  bool _approvalError = false;
  bool _approvalEnabled = false;
  List<Map<String, dynamic>> _pending = [];
  List<Map<String, dynamic>> _purchasePending = [];
  bool _purchasePendingError = false;
  bool _pendingLoading = true, _pendingError = false;
  bool _editing = false, _newsLoading = true, _tasksLoading = true;
  bool _projectAvailable = false;
  int? _revision;
  bool _saving = false;
  bool _loadFailed = false;
  String? _newsError, _tasksError;

  String? get _key {
    final session = widget.session;
    if (session.companyId == null || session.userId == null) return null;
    return 'workspace.home.${session.companyId}.${session.userId}';
  }

  @override
  void initState() {
    super.initState();
    _loadPreferences();
    _loadNews();
    _loadTaskNotifications();
    notificationRevision.addListener(_refreshNotifications);
    _notificationRefresh = Timer.periodic(const Duration(seconds: 20), (_) {
      _loadTaskNotifications();
      _loadNews(background: true);
    });
    _loadTasks();
    _loadExternalServices();
    supportFavoriteRefresh.addListener(_loadFavorites);
    _loadFavorites();
  }

  Future<void> _loadExternalServices() async {
    try {
      final result = await _api.get('/api/company/external-services') as Map;
      if (mounted)
        setState(
          () => _externalServices = (result['items'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(),
        );
    } catch (_) {
      if (mounted) setState(() => _externalServices = []);
    }
  }

  void _refreshNotifications() {
    _loadTaskNotifications();
    _loadNews(background: true);
    if (_approvalEnabled) {
      _loadApprovals();
      _loadPending();
    }
  }

  Future<void> _loadTaskNotifications() async {
    try {
      final response = await _api.get(
        '/api/notifications?unreadOnly=true&pageSize=100',
      );
      final items = (response['items'] as List)
          .whereType<Map>()
          .where(
            (item) =>
                item['sourceType'] == 'PERSONAL_TASK_DUE' ||
                item['sourceType'] == 'PURCHASE_REQUEST_APPROVAL_REQUESTED' ||
                item['sourceType'] == 'PURCHASE_REQUEST_APPROVED' ||
                item['sourceType'] == 'PURCHASE_APPROVAL_STEP_REQUESTED' ||
                item['sourceType'] == 'PURCHASE_APPROVAL_ACTION',
          )
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) {
        setState(() {
          _taskNotifications = items;
          _announcementDisplay = response['announcementDisplay'] == true;
          _approvalHomeDisplay = response['approvalHomeDisplay'] == true;
        });
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _announcementDisplay = false;
          _approvalHomeDisplay = false;
          _taskNotifications = [];
        });
    }
  }

  Future<void> _readTaskNotification(Map<String, dynamic> item) async {
    final id = item['notificationId'];
    if (id is! int) return;
    try {
      await _api.post('/api/notifications/$id/read', body: {});
      if (mounted)
        setState(
          () => _taskNotifications.removeWhere(
            (entry) => entry['notificationId'] == id,
          ),
        );
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ไม่สามารถบันทึกการอ่านได้ กรุณาลองอีกครั้ง'),
          ),
        );
    }
  }

  Future<void> _loadPreferences() async {
    final key = _key;
    if (key == null) return;
    try {
      final response = await _api.get('/api/company/workspace-home');
      if (response['approvalEnabled'] == true) {
        _loadApprovals();
        _loadPending();
      }
      final revision = response['revision'] as int;
      final available = [
        'shortcuts',
        'notifications',
        'tasks',
        if (response['approvalEnabled'] == true) 'approval',
        if (response['approvalEnabled'] == true) 'pending',
      ];
      dynamic data = response['settings'];
      var migrating = false;
      if (data == null) {
        try {
          final raw = await _preferences.getString(key);
          data = raw == null ? null : jsonDecode(raw);
          migrating = data is Map;
        } catch (_) {
          // Browser storage can be unavailable on a first visit.
        }
        if (data is! Map) data = {};
      }
      if (data is! Map) throw const FormatException();
      final order = (data['order'] as List? ?? [])
          .whereType<String>()
          .where(available.contains)
          .toSet()
          .toList();
      for (final id in available) {
        if (!order.contains(id)) order.add(id);
      }
      final hidden = (data['hidden'] as List? ?? []).whereType<String>();
      final personal = (data['personal'] as List? ?? [])
          .whereType<Map>()
          .map((v) => Map<String, dynamic>.from(v))
          .toList();
      if (!mounted) return;
      setState(() {
        _order = order;
        _approvalEnabled = response['approvalEnabled'] == true;
        _revision = revision;
        _loadFailed = false;
        _hidden
          ..clear()
          ..addAll(hidden);
        _personal = personal;
        _shortcutOrder = (data['shortcutOrder'] as List? ?? [])
            .whereType<String>()
            .toList();
        _dismissedAnnouncements
          ..clear()
          ..addAll(
            (data['dismissedAnnouncements'] as List? ?? []).whereType<String>(),
          );
      });
      if (migrating && await _savePreferences()) {
        try {
          await _preferences.remove(key);
        } catch (_) {
          // Saved server settings already take precedence over local storage.
        }
      }
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<void> _loadApprovals() async {
    if (mounted)
      setState(() {
        _approvalLoading = true;
        _approvalError = false;
      });
    _loadPurchaseApprovals();
    try {
      final response = await _api.get(
        '/api/company/travel-claims/approval-inbox',
      );
      final items = (response as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted)
        setState(() {
          _approvals = items;
          _approvalLoading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _approvalLoading = false;
          _approvalError = true;
        });
    }
  }

  Future<void> _loadPurchaseApprovals() async {
    try {
      final response = await _api.get('/api/company/purchase-approval/inbox');
      final items = ((response as Map)['items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (mounted)
        setState(() {
          _purchaseApprovals = items;
          _purchaseApprovalError = false;
        });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _purchaseApprovals = [];
          _purchaseApprovalError = !e.isForbidden && !e.isNotFound;
        });
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _purchaseApprovals = [];
          _purchaseApprovalError = true;
        });
    }
  }

  Future<void> _reviewPurchaseApproval(Map<String, dynamic> item) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PurchaseApprovalDetailDialog(api: _api, summary: item),
    );
    if (result == true && mounted) {
      await _loadPurchaseApprovals();
    }
  }

  Future<void> _loadPending() async {
    _loadPurchasePending();
    if (mounted)
      setState(() {
        _pendingLoading = true;
        _pendingError = false;
      });
    try {
      final response = await _api.get(
        '/api/company/travel-claims/my-pending-approvals',
      );
      final items = (response as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted)
        setState(() {
          _pending = items;
          _pendingLoading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _pendingError = true;
          _pendingLoading = false;
        });
    }
  }

  Future<void> _loadPurchasePending() async {
    final items = <Map<String, dynamic>>[];
    var hasError = false;
    for (final endpoint in ['my-pending', 'my-returned-work']) {
      try {
        final data =
            await _api.get('/api/company/purchase-approval/$endpoint') as Map;
        items.addAll(
          (data['items'] as List? ?? const []).whereType<Map>().map(
            Map<String, dynamic>.from,
          ),
        );
      } on ApiException catch (e) {
        if (!e.isForbidden && !e.isNotFound) hasError = true;
      } catch (_) {
        hasError = true;
      }
    }
    if (mounted)
      setState(() {
        _purchasePending = items;
        _purchasePendingError = hasError;
      });
  }

  Future<void> _purchasePendingAction(
    Map<String, dynamic> item,
    String action,
  ) async {
    if (action == 'RESUME') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('ยืนยันปลด Hold'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Divider(),
              Text(
                'ต้องการปลด Hold เพื่อดำเนินการเอกสารเลขที่ ${item['number'] ?? '-'} หรือไม่?',
              ),
              const Divider(),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('ยืนยัน'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    try {
      await _api.post(
        '/api/company/purchase-approval/${item['id']}/action',
        body: {'action': action},
      );
      if (!mounted) return;
      await _loadPurchasePending();
      if (!mounted) return;
      showTimedSnackBar(context, message: 'ทำรายการสำเร็จ');
      if (action == 'REOPEN')
        context.go(
          '/company/my-system/purchase-sc-request?requestId=${item['id']}',
        );
    } on ApiException catch (e) {
      if (mounted) showTimedSnackBar(context, message: e.message, error: true);
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'ไม่สามารถดำเนินการได้ กรุณาลองใหม่',
          error: true,
        );
    }
  }

  Future<void> _viewPurchasePendingDetail(Map<String, dynamic> item) async {
    try {
      final data = await _api.get('/api/purchasing/requests/${item['id']}');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => PurchaseApprovalDetailDialog(
          api: _api,
          fromList: true,
          summary: {
            ...Map<String, dynamic>.from(data as Map),
            'id': item['id'],
          },
        ),
      );
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'โหลดรายละเอียดเอกสารไม่สำเร็จ',
          error: true,
        );
    }
  }

  Widget _pendingCard() {
    if (_pendingLoading)
      return const Center(child: CircularProgressIndicator());
    if (_pending.isEmpty &&
        _purchasePending.isEmpty &&
        !_pendingError &&
        !_purchasePendingError)
      return const Text('ไม่มีเอกสารที่รอดำเนินการ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_pendingError)
          TextButton(
            onPressed: _loadPending,
            child: const Text('โหลดเอกสารค่าเดินทางอีกครั้ง'),
          ),
        if (_pending.isNotEmpty)
          Card(
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: ExpansionTile(
              initiallyExpanded: false,
              title: _approvalGroupTitle(_pending.length),
              children: [
                for (final item in _pending) ...[
                  const Divider(height: 1, thickness: .6),
                  _pendingItem(item),
                ],
              ],
            ),
          ),
        if (_purchasePendingError)
          TextButton(
            onPressed: _loadPurchasePending,
            child: const Text('โหลดใบแจ้งความต้องการสินค้าอีกครั้ง'),
          ),
        if (_purchasePending.isNotEmpty)
          Card(
            margin: const EdgeInsets.only(top: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: ExpansionTile(
              initiallyExpanded: false,
              title: _approvalGroupTitle(
                _purchasePending.length,
                label: 'ใบแจ้งความต้องการสินค้า',
              ),
              children: [
                for (final item in _purchasePending) ...[
                  const Divider(height: 1, thickness: .6),
                  _purchasePendingItem(item),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _openPendingWork(
    Map<String, dynamic> item,
    String menuCode,
  ) async {
    final path = '/api/document-workflow/$menuCode/${item['id']}';
    final task = item['taskId'];
    final worker = item['status'] == 'WORK_RETURNED';
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DocumentWorkflowDialog(
        documentNumber: item['number']?.toString(),
        load: () => _api.get(
          path,
          query: {
            if (task != null) 'taskId': '$task',
            if (worker) 'responsibleQueue': 'true',
          },
        ),
        read: (query) => _api.get(
          path,
          query: {...query, if (worker) 'responsibleQueue': 'true'},
        ),
        perform: (body) => _api.post('$path/actions', body: body),
        onSuccess: () => showTimedSnackBar(context, message: 'ทำรายการสำเร็จ'),
        onMessage: (message, error) =>
            showTimedSnackBar(context, message: message, error: error),
      ),
    );
    if (mounted) await _loadPending();
  }

  Widget _purchasePendingItem(Map<String, dynamic> item) {
    final status = item['status'];
    final label = switch (status) {
      'RETURNED' => 'ตีกลับ',
      'HOLD' => 'พักเอกสาร',
      'CANCELLED' => 'ยกเลิก',
      _ => 'ไม่อนุมัติ',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _documentHeading(item),
                if (status == 'WAITING_ACKNOWLEDGEMENT' ||
                    status == 'WORK_RETURNED') ...[
                  Text('รายการ: ${item['taskName'] ?? '-'}'),
                  _pendingStatusBadge(
                    status == 'WORK_RETURNED' ? 'ตีกลับ' : 'รอรับทราบ',
                    error: status == 'WORK_RETURNED',
                  ),
                  if (status == 'WORK_RETURNED' && item['reason'] != null)
                    Text('เหตุผล: ${item['reason']}'),
                ] else ...[
                  Text(
                    'วันที่ส่งขออนุมัติ: ${_approvalDate(item['submittedAt'])}',
                  ),
                  if (status == 'PENDING')
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _pendingStatusBadge('รออนุมัติ'),
                        Text(
                          item['approverName']?.toString().trim().isNotEmpty ==
                                  true
                              ? '${item['approverName']}'
                              : 'ไม่พบผู้อนุมัติ',
                        ),
                      ],
                    )
                  else ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _pendingStatusBadge(label, error: true),
                        Text(
                          '${item['actionBy'] ?? '–'} · ${_approvalDate(item['actionAt'])}',
                        ),
                      ],
                    ),
                    Text(
                      'เหตุผล: ${item['reason']?.toString().trim().isNotEmpty == true ? item['reason'] : 'ไม่ได้ระบุ'}',
                    ),
                  ],
                ],
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (status == 'WAITING_ACKNOWLEDGEMENT' ||
                  status == 'WORK_RETURNED')
                _detailLink(
                  () => _openPendingWork(item, '69002'),
                  label: 'ดำเนินการ',
                )
              else
                _detailLink(() => _viewPurchasePendingDetail(item)),
              if (item['canResume'] == true || item['canReopen'] == true)
                _detailLink(
                  () => item['canResume'] == true
                      ? _purchasePendingAction(item, 'RESUME')
                      : _purchasePendingAction(item, 'REOPEN'),
                  label: 'ดำเนินการ',
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pendingItem(Map<String, dynamic> item) {
    final status = item['status']?.toString() ?? 'PENDING';
    final returned = status == 'RETURNED';
    final acknowledge =
        (status == 'CANCELLED' || status == 'HOLD') &&
        item['canAcknowledge'] != false;
    final statusLabel = switch (status) {
      'RETURNED' => 'ตีกลับ',
      'CANCELLED' => 'ยกเลิก',
      'HOLD' => 'พักเอกสาร',
      _ => 'รออนุมัติ',
    };
    final detail = status == 'PENDING'
        ? 'รออนุมัติ: ${item['approverName']?.toString().isNotEmpty == true ? item['approverName'] : 'ไม่พบผู้อนุมัติ'}'
        : '${item['actionBy'] ?? '–'} · ${_approvalDate(item['actionAt'])}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _documentHeading(item),
                if (status == 'WAITING_ACKNOWLEDGEMENT')
                  _pendingStatusBadge('รอรับทราบ')
                else ...[
                  Text(
                    'วันที่ส่งขออนุมัติ: ${_approvalDate(item['submittedAt'])}',
                  ),
                  if (status == 'PENDING')
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _pendingStatusBadge('รออนุมัติ'),
                        Text(
                          item['approverName']?.toString().isNotEmpty == true
                              ? '${item['approverName']}'
                              : 'ไม่พบผู้อนุมัติ',
                        ),
                      ],
                    )
                  else ...[
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        _pendingStatusBadge(statusLabel, error: true),
                        Text(detail),
                      ],
                    ),
                    Text(
                      'เหตุผล: ${item['reason']?.toString().trim().isNotEmpty == true ? item['reason'] : 'ไม่ได้ระบุ'}',
                    ),
                  ],
                ],
              ],
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (status == 'WAITING_ACKNOWLEDGEMENT')
                _detailLink(
                  () => _openPendingWork(item, '66001'),
                  label: 'ดำเนินการ',
                )
              else
                _detailLink(() => _viewPendingDetail(item)),
              if (returned)
                _detailLink(
                  () => context.go(
                    '/company/my-system/travel?claimId=${item['id']}',
                  ),
                  label: 'ดำเนินการ',
                ),
              if (status == 'HOLD' && item['canResume'] == true)
                _detailLink(() => _resumeForEditing(item), label: 'ดำเนินการ'),
              if (acknowledge)
                TextButton(
                  onPressed: () => _acknowledgePending(item),
                  child: const Text('รับทราบ'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pendingStatusBadge(String label, {bool error = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: error
          ? Theme.of(context).colorScheme.error
          : Theme.of(context).colorScheme.primary.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: error
            ? Theme.of(context).colorScheme.onError
            : Theme.of(context).colorScheme.primary,
      ),
    ),
  );

  Future<void> _viewPendingDetail(Map<String, dynamic> item) async {
    final action = await showDialog<String>(
      context: context,
      builder: (_) =>
          TravelApprovalDetailDialog(api: _api, summary: item, readOnly: true),
    );
    if (action != null && mounted) {
      await _loadPending();
      if (mounted)
        showTimedSnackBar(
          context,
          message: travelApprovalResultMessage(action),
        );
    }
  }

  Future<void> _resumeForEditing(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('ยืนยันดำเนินการ'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Divider(thickness: .6),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'ปลด Hold เอกสาร ${item['number']} เพื่อแก้ไขหรือไม่? หากเอกสารรออนุมัติ ระบบจะย้อนเป็นฉบับร่างและต้องส่งอนุมัติใหม่',
              ),
            ),
            const Divider(thickness: .6),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('ยืนยัน'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _api.post(
        '/api/company/travel-claims/${item['id']}/document-action',
        body: {'action': 'RESUME_EDIT'},
      );
      if (mounted)
        context.go('/company/my-system/travel?claimId=${item['id']}');
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'ไม่สามารถปลด Hold เพื่อแก้ไขได้ กรุณาตรวจสอบสถานะและสิทธิ์',
          error: true,
        );
    }
  }

  Future<void> _acknowledgePending(Map<String, dynamic> item) async {
    try {
      await _api.post(
        '/api/company/travel-claims/${item['id']}/acknowledge-approval-event/${item['historyId']}',
        body: {},
      );
      await _loadPending();
    } catch (_) {
      if (mounted)
        showTimedSnackBar(
          context,
          message: 'บันทึกการรับทราบไม่สำเร็จ กรุณาลองอีกครั้ง',
          error: true,
        );
    }
  }

  Future<void> _reviewApproval(Map<String, dynamic> item) async {
    final changed = await showDialog<String>(
      context: context,
      builder: (_) => TravelApprovalDetailDialog(api: _api, summary: item),
    );
    if (changed != null && mounted) {
      await _loadApprovals();
      if (mounted)
        showTimedSnackBar(
          context,
          message: travelApprovalResultMessage(changed),
        );
    }
  }

  Widget _approvalCard() {
    if (_approvalLoading)
      return const Center(child: CircularProgressIndicator());
    if (_approvals.isEmpty &&
        _purchaseApprovals.isEmpty &&
        !_purchaseApprovalError &&
        !_approvalError)
      return const Text('ไม่มีเอกสารรออนุมัติ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_approvalError)
          TextButton(
            onPressed: _loadApprovals,
            child: const Text('โหลดรายการอนุมัติค่าเดินทางอีกครั้ง'),
          ),
        if (_approvals.isNotEmpty)
          Card(
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: ExpansionTile(
              initiallyExpanded: false,
              title: _approvalGroupTitle(_approvals.length),
              children: [
                for (final item in _approvals) ...[
                  const Divider(height: 1, thickness: .6),
                  ListTile(
                    title: _approvalDocumentHeading(item),
                    subtitle: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_approvalOwner(item)}\nวันที่–เวลาส่งอนุมัติ: ${_approvalDate(item['submittedAt'])}${item['total'] == null ? '' : '   ·   รวมเงิน ${_approvalMoney(item['total'])} บาท'}',
                        ),
                        _pendingStatusBadge('รออนุมัติ'),
                      ],
                    ),
                    isThreeLine: true,
                    trailing: _detailLink(() => _reviewApproval(item)),
                  ),
                ],
              ],
            ),
          ),
        if (_purchaseApprovals.isNotEmpty)
          Card(
            margin: EdgeInsets.only(top: _approvals.isEmpty ? 0 : 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: ExpansionTile(
              initiallyExpanded: false,
              title: _approvalGroupTitle(
                _purchaseApprovals.length,
                label: 'ใบแจ้งความต้องการสินค้า',
              ),
              children: [
                for (final item in _purchaseApprovals) ...[
                  const Divider(height: 1, thickness: .6),
                  ListTile(
                    title: _approvalDocumentHeading(item),
                    subtitle: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_approvalOwner(item)}\nวันที่–เวลาส่งอนุมัติ: ${_approvalDate(item['submittedAt'])}${item['total'] == null ? '' : '   ·   รวมเงิน ${_approvalMoney(item['total'])} บาท'}',
                        ),
                        _pendingStatusBadge('รออนุมัติ'),
                      ],
                    ),
                    isThreeLine: true,
                    trailing: _detailLink(() => _reviewPurchaseApproval(item)),
                  ),
                ],
              ],
            ),
          ),
        if (_purchaseApprovalError)
          TextButton(
            onPressed: _loadPurchaseApprovals,
            child: const Text(
              'โหลดรายการอนุมัติใบแจ้งความต้องการสินค้าอีกครั้ง',
            ),
          ),
      ],
    );
  }

  Widget _approvalGroupTitle(int count, {String label = 'เบิกค่าเดินทาง'}) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 8),
        Chip(
          label: Text(
            '$count เอกสาร',
            style: TextStyle(color: colors.onPrimaryContainer),
          ),
          backgroundColor: colors.primaryContainer,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          side: BorderSide.none,
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }

  Widget _detailLink(VoidCallback onPressed, {String label = 'ดูรายละเอียด'}) =>
      TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          minimumSize: const Size(0, 36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
        child: Text(label),
      );

  Widget _approvalDocumentHeading(Map<String, dynamic> item) => Wrap(
    spacing: 16,
    children: [
      Text('${item['number'] ?? '-'}'),
      Text('วันที่–เวลาบันทึก: ${_approvalDate(item['createdAt'])}'),
    ],
  );

  String _approvalOwner(Map<String, dynamic> item) {
    final department = '${item['department'] ?? ''}'.trim();
    final name =
        '${item['ownerFullName'] ?? item['ownerName'] ?? item['requesterName'] ?? ''}'
            .trim();
    final nickname = '${item['ownerNickname'] ?? ''}'.trim();
    final displayName = nickname.isEmpty ? name : '$name ($nickname)';
    return '${department.isEmpty ? '-' : department} / ${displayName.isEmpty ? '-' : displayName}';
  }

  Widget _documentHeading(Map<String, dynamic> item) => Wrap(
    spacing: 16,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text('${item['number']}'),
      Text(
        'วันที่จัดทำ: ${_documentDate(item['createdAt'] ?? item['date'])}',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    ],
  );

  String _approvalDate(dynamic value) {
    final date = DateTime.tryParse('$value');
    if (date == null) return 'ไม่มีข้อมูลเดิม';
    final local = date.isUtc ? date.toLocal() : date;
    return '${CompanyDateFormatter.formatDateByYearFormat(local, companySetupController.current?.yearFormat ?? 'AD')} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  String _documentDate(dynamic value) {
    final date = DateTime.tryParse('$value');
    return date == null
        ? 'ไม่มีข้อมูลเดิม'
        : CompanyDateFormatter.formatDateByYearFormat(
            date.isUtc ? date.toLocal() : date,
            companySetupController.current?.yearFormat ?? 'AD',
          );
  }

  String _approvalMoney(dynamic value) => ((value as num?) ?? 0)
      .toStringAsFixed(2)
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

  Future<void> _loadFavorites() async {
    if (mounted)
      setState(() {
        _favoritesLoading = true;
        _favoritesError = false;
      });
    try {
      final results = await Future.wait([
        _api.get('/api/user-favorites'),
        NavigationMenuRepository(apiClient: _api).getMenus(),
      ]);
      final favorites = (results[0] as List)
          .whereType<Map>()
          .map((item) => UserFavorite.fromJson(Map<String, dynamic>.from(item)))
          .toList();
      final menus = results[1] as List<NavigationMenuGroup>;
      final visible = menus
          .expand((group) => group.items)
          .map((item) => item.code.trim().toUpperCase())
          .toSet();
      if (mounted)
        setState(() {
          _favorites = favorites
              .where(
                (item) => visible.contains(item.menuCode.trim().toUpperCase()),
              )
              .toList();
          _favoritesLoading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _favoritesLoading = false;
          _favoritesError = true;
        });
    }
  }

  List<UserFavorite> get _sortedFavorites {
    final positions = <String, int>{};
    for (var i = 0; i < _shortcutOrder.length; i++) {
      positions.putIfAbsent(_shortcutOrder[i].toUpperCase(), () => i);
    }
    final indexed = _favorites.asMap().entries.toList();
    indexed.sort((a, b) {
      final left =
          positions[a.value.menuCode.toUpperCase()] ??
          _shortcutOrder.length + a.key;
      final right =
          positions[b.value.menuCode.toUpperCase()] ??
          _shortcutOrder.length + b.key;
      return left.compareTo(right);
    });
    return indexed.map((entry) => entry.value).toList();
  }

  Future<void> _reorderShortcut(String source, String target) async {
    if (_saving || _revision == null || source == target) return;
    final visible = _sortedFavorites.map((item) => item.menuCode).toList();
    final from = visible.indexOf(source), to = visible.indexOf(target);
    if (from < 0 || to < 0) return;
    visible.insert(to, visible.removeAt(from));
    final visibleKeys = visible.map((code) => code.toUpperCase()).toSet();
    setState(
      () => _shortcutOrder = [
        ...visible,
        ..._shortcutOrder.where(
          (code) => !visibleKeys.contains(code.toUpperCase()),
        ),
      ],
    );
    await _savePreferences();
  }

  Future<bool> _savePreferences() async {
    final key = _key;
    if (key == null || _revision == null || _saving) return false;
    setState(() => _saving = true);
    try {
      final response = await _api.put(
        '/api/company/workspace-home',
        body: {
          'revision': _revision,
          'settings': {
            'order': _order,
            'shortcutOrder': _shortcutOrder,
            'hidden': _hidden.toList(),
            'personal': _personal,
            'dismissedAnnouncements': _dismissedAnnouncements.toList(),
          },
        },
      );
      _revision = response['revision'] as int;
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('บันทึกไม่สำเร็จ กรุณาตรวจสอบข้อมูลอีกครั้ง'),
          ),
        );
      }
      if (mounted) await _loadPreferencesAfterError();
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _loadPreferencesAfterError() async {
    setState(() {
      _revision = null;
      _editing = false;
    });
    await _loadPreferences();
  }

  Future<void> _loadNews({bool background = false}) async {
    if (mounted && !background) {
      setState(() {
        _newsLoading = true;
        _newsError = null;
      });
    }
    try {
      final result = await _api.get(
        '/api/company/intranet/home',
        query: {'type': 'ANNOUNCEMENT'},
      );
      if (result is! Map || result['items'] is! List) {
        throw const FormatException();
      }
      if (mounted) {
        setState(() {
          _newsError = null;
          _announcements = (result['items'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        });
      }
    } catch (error) {
      if (mounted &&
          error is ApiException &&
          (error.isUnauthorized || error.isForbidden)) {
        setState(() {
          _announcements = [];
          _newsError = null;
        });
      } else if (mounted && !background) {
        setState(() => _newsError = 'โหลดประกาศไม่สำเร็จ');
      }
    } finally {
      if (mounted) setState(() => _newsLoading = false);
    }
  }

  Future<void> _loadTasks() async {
    if (mounted) {
      setState(() {
        _tasksLoading = true;
        _tasksError = null;
      });
    }
    try {
      final result = await _api.get('/api/company/project-management/my-tasks');
      if (result is! List) throw const FormatException();
      if (mounted) {
        setState(() {
          _projectAvailable = true;
          _projectTasks = result
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _projectAvailable = !e.isForbidden && !e.isNotFound;
          _tasksError = _projectAvailable ? 'โหลดงาน Project ไม่สำเร็จ' : null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _tasksError = 'โหลดงาน Project ไม่สำเร็จ');
    } finally {
      if (mounted) setState(() => _tasksLoading = false);
    }
  }

  Future<void> _addTask() async {
    var taskName = '';
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('เพิ่มงานของฉัน'),
        content: TextField(
          onChanged: (value) => taskName = value,
          autofocus: true,
          maxLength: 100,
          decoration: const InputDecoration(labelText: 'ชื่องาน *'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () {
              final value = taskName.trim();
              if (value.isNotEmpty) Navigator.pop(context, value);
            },
            child: const Text('เพิ่มงาน'),
          ),
        ],
      ),
    );
    if (!mounted || name == null) return;
    final random = Random.secure();
    final taskId = List.generate(
      16,
      (_) => random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    setState(() => _personal.add({'id': taskId, 'name': name, 'done': false}));
    await _savePreferences();
  }

  Future<void> _setTaskDueDate(int index) async {
    final existing = DateTime.tryParse('${_personal[index]['dueDate'] ?? ''}');
    final now = DateTime.now();
    final choice = await showDatePicker(
      context: context,
      initialDate: existing ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (!mounted || choice == null) return;
    final random = Random.secure();
    setState(() {
      _personal[index]['id'] ??= List.generate(
        16,
        (_) => random.nextInt(256),
      ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
      _personal[index]['dueDate'] =
          '${choice.year.toString().padLeft(4, '0')}-${choice.month.toString().padLeft(2, '0')}-${choice.day.toString().padLeft(2, '0')}';
    });
    await _savePreferences();
  }

  String _taskDueLabel(Map<String, dynamic> task) {
    final due = DateTime.tryParse('${task['dueDate'] ?? ''}');
    if (due == null) return 'งานส่วนตัว';
    return 'ครบกำหนด ${CompanyDateFormatter.formatDateByYearFormat(due, companySetupController.current?.yearFormat ?? 'AD')}';
  }

  @override
  void dispose() {
    _notificationRefresh?.cancel();
    notificationRevision.removeListener(_refreshNotifications);
    supportFavoriteRefresh.removeListener(_loadFavorites);
    if (widget.api == null) _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = widget.session.displayName ?? widget.session.username ?? '';
    return LayoutBuilder(
      builder: (context, constraints) {
        final visibleCards = [
          for (var i = 0; i < _order.length; i++)
            if ((_order[i] != 'approval' && _order[i] != 'pending' ||
                    _approvalHomeDisplay) &&
                (_editing || !_hidden.contains(_order[i])))
              i,
        ];
        final wide = constraints.maxWidth >= 900 && visibleCards.length > 1;
        return ListView(
          padding: const EdgeInsets.all(10),
          children: [
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 12,
                  spacing: 16,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ValueListenableBuilder<Uint8List?>(
                          valueListenable: userProfileAvatarNotifier,
                          builder: (context, avatar, _) => CircleAvatar(
                            radius: 26,
                            backgroundColor: theme.colorScheme.primaryContainer,
                            foregroundImage: avatar == null
                                ? null
                                : MemoryImage(avatar),
                            child: avatar == null
                                ? Icon(
                                    Icons.person_outline,
                                    color: theme.colorScheme.onPrimaryContainer,
                                  )
                                : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'หน้าหลักของฉัน',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'ยินดีต้อนรับ $name',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    OutlinedButton.icon(
                      onPressed: _revision == null || _saving
                          ? null
                          : () {
                              setState(() => _editing = !_editing);
                              if (!_editing) _savePreferences();
                            },
                      icon: Icon(_editing ? Icons.check : Icons.tune),
                      label: Text(
                        _editing ? 'เสร็จสิ้นการจัดหน้า' : 'จัดหน้าของฉัน',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_externalServices.isNotEmpty) ...[
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const ListTile(
                      leading: Icon(Icons.open_in_new),
                      title: Text('บริการภายนอก'),
                    ),
                    const Divider(height: 1, thickness: .6),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _externalServices
                            .map(
                              (item) => OutlinedButton.icon(
                                onPressed: () => launchUrl(
                                  Uri.parse(item['url'] as String),
                                  mode: LaunchMode.externalApplication,
                                ),
                                icon: const Icon(Icons.open_in_new),
                                label: Text('${item['name']}'),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_loadFailed)
              TextButton.icon(
                onPressed: _loadPreferences,
                icon: const Icon(Icons.refresh),
                label: const Text('โหลดการจัดหน้าและงานส่วนตัวอีกครั้ง'),
              ),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var column = 0; column < 2; column++) ...[
                    if (column > 0) const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        children: [
                          for (
                            var position = column;
                            position < visibleCards.length;
                            position += 2
                          ) ...[
                            if (position >= 2) const SizedBox(height: 16),
                            _card(
                              _order[visibleCards[position]],
                              visibleCards[position],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              )
            else
              Column(
                children: [
                  for (
                    var position = 0;
                    position < visibleCards.length;
                    position++
                  ) ...[
                    if (position > 0) const SizedBox(height: 16),
                    _card(
                      _order[visibleCards[position]],
                      visibleCards[position],
                    ),
                  ],
                ],
              ),
            if (!_editing && _order.every(_hidden.contains))
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'ยังไม่ได้เลือกส่วนที่จะแสดง กดจัดหน้าของฉันเพื่อเลือก',
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _card(String id, int index) {
    final theme = Theme.of(context);
    final news = id == 'notifications';
    final isHidden = _hidden.contains(id);
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_editing)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  const Text('จัดตำแหน่ง'),
                  IconButton(
                    tooltip: 'เลื่อนขึ้น',
                    onPressed: index == 0
                        ? null
                        : () => setState(() {
                            final x = _order.removeAt(index);
                            _order.insert(index - 1, x);
                          }),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    tooltip: 'เลื่อนลง',
                    onPressed: index == _order.length - 1
                        ? null
                        : () => setState(() {
                            final x = _order.removeAt(index);
                            _order.insert(index + 1, x);
                          }),
                    icon: const Icon(Icons.arrow_downward),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      if (isHidden) {
                        _hidden.remove(id);
                      } else {
                        _hidden.add(id);
                      }
                    }),
                    child: Text(isHidden ? 'แสดงส่วนนี้' : 'ซ่อนส่วนนี้'),
                  ),
                ],
              ),
            ),
          ListTile(
            leading: CircleAvatar(
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(
                id == 'shortcuts'
                    ? Icons.star_outline_rounded
                    : news
                    ? Icons.notifications_outlined
                    : id == 'approval' || id == 'pending'
                    ? Icons.approval_outlined
                    : Icons.task_alt,
                color: theme.colorScheme.primary,
              ),
            ),
            title: Text(
              id == 'shortcuts'
                  ? 'เมนูลัดของฉัน'
                  : news
                  ? 'แจ้งเตือนของฉัน'
                  : id == 'pending'
                  ? 'รอดำเนินการ'
                  : id == 'approval'
                  ? 'การอนุมัติของฉัน'
                  : 'งานของฉัน',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            trailing: id == 'pending' ? _pendingStatusSummary() : null,
            subtitle: Text(
              id == 'shortcuts'
                  ? 'เมนูที่เลือกไว้'
                  : news
                  ? 'ประกาศจาก Intranet'
                  : id == 'pending'
                  ? 'เอกสารและงานที่ต้องดำเนินการ'
                  : id == 'approval'
                  ? 'เอกสารที่ส่งถึงคุณ'
                  : 'งาน Project และงานส่วนตัว',
            ),
          ),
          if (!isHidden) ...[
            Divider(
              height: 1,
              thickness: 0.6,
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: id == 'shortcuts'
                  ? _shortcuts()
                  : news
                  ? _notifications()
                  : id == 'pending'
                  ? _pendingCard()
                  : id == 'approval'
                  ? _approvalCard()
                  : _tasks(),
            ),
          ],
        ],
      ),
    );
  }

  Widget? _pendingStatusSummary() {
    final labels = <String, String>{
      'RETURNED': 'ตีกลับ',
      'CANCELLED': 'ยกเลิก',
      'HOLD': 'พักเอกสาร',
    };
    final summaries = <String>[];
    for (final entry in labels.entries) {
      final count = [..._pending, ..._purchasePending]
          .where(
            (item) =>
                item['status'] == entry.key ||
                (entry.key == 'RETURNED' && item['status'] == 'WORK_RETURNED'),
          )
          .length;
      if (count > 0) summaries.add('${entry.value} $count เอกสาร');
    }
    if (summaries.isEmpty) return null;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Text(
        summaries.join(' · '),
        textAlign: TextAlign.end,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.error,
        ),
      ),
    );
  }

  Widget _shortcuts() {
    if (_favoritesLoading)
      return const Center(child: CircularProgressIndicator());
    if (_favoritesError)
      return TextButton.icon(
        onPressed: _loadFavorites,
        icon: const Icon(Icons.refresh),
        label: const Text('โหลดเมนูลัดอีกครั้ง'),
      );
    if (_favorites.isEmpty)
      return const Text('กดดาวที่หน้าเมนูเพื่อเพิ่มเมนูลัด');
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in _sortedFavorites)
            SizedBox(
              width: ((constraints.maxWidth - 16) / 3).clamp(
                0,
                double.infinity,
              ),
              child: DragTarget<String>(
                onWillAcceptWithDetails: (details) =>
                    !_saving &&
                    _revision != null &&
                    details.data != item.menuCode,
                onAcceptWithDetails: (details) =>
                    _reorderShortcut(details.data, item.menuCode),
                builder: (context, candidates, rejected) => Draggable<String>(
                  data: item.menuCode,
                  maxSimultaneousDrags: _saving || _revision == null ? 0 : 1,
                  feedback: Material(
                    color: Colors.transparent,
                    child: Container(
                      width: ((constraints.maxWidth - 16) / 3).clamp(
                        0,
                        double.infinity,
                      ),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        item.menuName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  childWhenDragging: Opacity(
                    opacity: .35,
                    child: _shortcutTile(item, colors),
                  ),
                  child: _shortcutTile(
                    item,
                    colors,
                    highlighted: candidates.isNotEmpty,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _shortcutTile(
    UserFavorite item,
    ColorScheme colors, {
    bool highlighted = false,
  }) => Material(
    color: colors.primaryContainer.withValues(alpha: highlighted ? 0.75 : 0.22),
    borderRadius: BorderRadius.circular(8),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        final path =
            AppMenuRouteRegistry.byMenuCode(item.menuCode)?.path ??
            item.routePath;
        if (path != null && path.trim().isNotEmpty) context.go(path.trim());
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            Icon(
              resolveNavigationIcon(
                item.iconName,
                fallback: Icons.star_outline_rounded,
              ),
              color: colors.primary,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                item.menuName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _notifications() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final item in _taskNotifications)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_available_outlined),
          title: Text('${item['title'] ?? 'งานส่วนตัว'}'),
          subtitle: Text('${item['message'] ?? ''}'),
          trailing: TextButton(
            onPressed: () => _readTaskNotification(item),
            child: const Text('รับทราบ'),
          ),
        ),
      if (_announcementDisplay) _news(),
      if (!_announcementDisplay && _taskNotifications.isEmpty)
        const Text('ไม่มีแจ้งเตือนสำหรับคุณ'),
    ],
  );

  Widget _news() {
    if (_newsLoading) return const Center(child: CircularProgressIndicator());
    if (_newsError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_newsError!),
          TextButton.icon(
            onPressed: _loadNews,
            icon: const Icon(Icons.refresh),
            label: const Text('ลองอีกครั้ง'),
          ),
        ],
      );
    }
    final visible = _announcements
        .where(
          (item) =>
              item['id'] == null ||
              !_dismissedAnnouncements.contains(item['id'].toString()),
        )
        .toList();
    if (visible.isEmpty) return const Text('ไม่มีประกาศสำหรับคุณ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in visible) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${item['title'] ?? '-'}'),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${item['body'] ?? item['summary'] ?? ''}'),
                Text(
                  _announcementDetails(item),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if ((item['imageData'] ?? '').toString().isNotEmpty)
                  TextButton.icon(
                    onPressed: () => _showAnnouncementImage(item),
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: const Text('ดูรูปแนบ'),
                  ),
                if ((item['sourceUrl'] ?? '').toString().trim().isNotEmpty)
                  TextButton.icon(
                    onPressed: () =>
                        _openAnnouncementLink(item['sourceUrl'].toString()),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('เปิดลิงก์อ้างอิง'),
                  ),
              ],
            ),
            trailing: item['id'] == null
                ? null
                : OutlinedButton.icon(
                    onPressed: _saving || _revision == null || _editing
                        ? null
                        : () async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (dialogContext) => AlertDialog(
                                title: const Text('ยืนยันการซ่อนประกาศ'),
                                content: Text(
                                  'ไม่ต้องแสดง “${item['title'] ?? 'ประกาศนี้'}” อีกใช่หรือไม่?',
                                ),
                                actions: [
                                  OutlinedButton(
                                    onPressed: () =>
                                        Navigator.pop(dialogContext, false),
                                    child: const Text('ยกเลิก'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(dialogContext, true),
                                    child: const Text('ยืนยัน'),
                                  ),
                                ],
                              ),
                            );
                            if (!mounted ||
                                confirmed != true ||
                                _saving ||
                                _revision == null ||
                                _editing)
                              return;
                            setState(
                              () => _dismissedAnnouncements.add(
                                item['id'].toString(),
                              ),
                            );
                            await _savePreferences();
                          },
                    icon: const Icon(Icons.visibility_off_outlined, size: 18),
                    label: const Text('ไม่ต้องแสดงอีก'),
                  ),
          ),
          Divider(
            height: 1,
            thickness: 0.6,
            color: Theme.of(
              context,
            ).colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ],
      ],
    );
  }

  String _announcementDetails(Map<String, dynamic> item) {
    final creator = (item['createdByName'] ?? '').toString().trim();
    final date = DateTime.tryParse('${item['createdAt'] ?? ''}')?.toLocal();
    final parts = <String>[];
    if (creator.isNotEmpty) parts.add('ผู้บันทึก $creator');
    if (date != null) {
      final yearFormat = companySetupController.current?.yearFormat ?? '';
      final day = CompanyDateFormatter.formatDateByYearFormat(date, yearFormat);
      final hour = date.hour.toString().padLeft(2, '0');
      final minute = date.minute.toString().padLeft(2, '0');
      parts.add('วันที่บันทึก $day $hour:$minute');
    }
    return parts.join('  ·  ');
  }

  void _showAnnouncementImage(Map<String, dynamic> item) {
    try {
      final bytes = base64Decode(item['imageData'].toString());
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('${item['title'] ?? 'รูปแนบ'}'),
          content: SizedBox(
            width: 700,
            child: InteractiveViewer(
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('ปิด'),
            ),
          ],
        ),
      );
    } catch (_) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('ไม่สามารถเปิดรูปแนบได้')));
    }
  }

  Future<void> _openAnnouncementLink(String value) async {
    final text = value.trim();
    final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    }
    if (mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('ไม่สามารถเปิดลิงก์ได้')));
  }

  Widget _tasks() {
    final canEdit = !_saving && _revision != null;
    final active = _projectTasks.where(
      (v) => v['status'] != 'COMPLETED' && v['status'] != 'CANCELLED',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_tasksLoading) const LinearProgressIndicator(),
        if (_tasksError != null)
          Row(
            children: [
              Expanded(child: Text(_tasksError!)),
              TextButton(
                onPressed: _loadTasks,
                child: const Text('ลองอีกครั้ง'),
              ),
            ],
          ),
        for (final item in active.take(5))
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.work_outline),
            title: Text('${item['name'] ?? '-'}'),
            subtitle: Text('Project: ${item['projectName'] ?? '-'}'),
          ),
        for (var i = 0; i < _personal.length; i++)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _personal[i]['done'] == true,
            title: Text('${_personal[i]['name'] ?? ''}'),
            subtitle: Text(_taskDueLabel(_personal[i])),
            secondary: IconButton(
              tooltip: 'กำหนดวันครบกำหนด',
              onPressed: canEdit ? () => _setTaskDueDate(i) : null,
              icon: const Icon(Icons.event_outlined),
            ),
            onChanged: !canEdit
                ? null
                : (value) {
                    setState(() => _personal[i]['done'] = value == true);
                    _savePreferences();
                  },
          ),
        if (!_tasksLoading &&
            _tasksError == null &&
            active.isEmpty &&
            _personal.isEmpty &&
            _revision != null)
          const Text('ยังไม่มีงานของคุณ'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: canEdit ? _addTask : null,
              icon: const Icon(Icons.add),
              label: const Text('เพิ่มงานส่วนตัว'),
            ),
            if (_projectAvailable)
              TextButton(
                onPressed: () => context.go('/company/my-project-tasks'),
                child: const Text('ดูงาน Project ทั้งหมด'),
              ),
          ],
        ),
      ],
    );
  }
}
