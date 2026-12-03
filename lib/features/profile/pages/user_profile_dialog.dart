import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart' show FilePickerResult;
import 'package:flutter/material.dart';

import '../../../app/theme/laoo_typography.dart';
import '../../../app/theme/workspace_theme_presets.dart';
import '../../../core/auth/app_auth_controller.dart';
import '../../../core/auth/auth_session.dart';
import '../../../core/navigation/menu_style_preferences.dart';
import '../../../core/widgets/auto_dismiss_message.dart';
import '../../../core/widgets/chart_display_preferences.dart';
import '../../assistant/ai_chat_settings_card.dart' show aiChatSettingsRevision;
import '../data/user_profile_repository.dart';
import 'profile_image_picker.dart';
import 'list_display_dialog.dart';

Future<void> saveUserProfileTheme(String themeCode) =>
    UserProfileRepository().saveTheme(themeCode);

final ValueNotifier<Uint8List?> userProfileAvatarNotifier = ValueNotifier(null);
final ValueNotifier<String?> userProfileIntroductionNotifier = ValueNotifier(
  null,
);
final ValueNotifier<String> userDefaultViewModeNotifier = ValueNotifier('LIST');

class UserProfileThemeLoader extends StatefulWidget {
  const UserProfileThemeLoader({super.key});
  @override
  State<UserProfileThemeLoader> createState() => _UserProfileThemeLoaderState();
}

class _UserProfileThemeLoaderState extends State<UserProfileThemeLoader> {
  final _repo = UserProfileRepository();
  String? _loadedUser;

  @override
  void initState() {
    super.initState();
    appAuthController.addListener(_loadForCurrentUser);
    _loadForCurrentUser();
  }

  @override
  void dispose() {
    appAuthController.removeListener(_loadForCurrentUser);
    super.dispose();
  }

  Future<void> _loadForCurrentUser() async {
    final session = appAuthController.session;
    final identity = _identity(session);
    if (session == null) {
      _loadedUser = null;
      userProfileAvatarNotifier.value = null;
      userProfileIntroductionNotifier.value = null;
      userDefaultChartModeNotifier.value = 'horizontal';
      return;
    }
    if (identity == _loadedUser) {
      return;
    }
    _loadedUser = identity;
    userDefaultChartModeNotifier.value = 'horizontal';
    final requestIdentity = identity;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _loadedUser == requestIdentity) {
        workspaceThemeController.value = workspaceThemeByCode(
          defaultWorkspaceThemeCode,
        );
      }
    });
    try {
      final profile = await _repo.get();
      final code = profile['themeCode']?.toString();
      final menuStyle = profile['menuStyleCode']
          ?.toString()
          .trim()
          .toUpperCase();
      final avatar = profile['avatarDataBase64']?.toString();
      final introduction = profile['introduction']?.toString().trim();
      final defaultViewMode = profile['defaultViewMode']
          ?.toString()
          .trim()
          .toUpperCase();
      if (_loadedUser == requestIdentity &&
          avatar != null &&
          avatar.isNotEmpty) {
        userProfileAvatarNotifier.value = base64Decode(avatar);
      } else if (_loadedUser == requestIdentity) {
        userProfileAvatarNotifier.value = null;
      }
      if (_loadedUser == requestIdentity) {
        userProfileIntroductionNotifier.value =
            introduction == null || introduction.isEmpty ? null : introduction;
      }
      if (mounted &&
          _loadedUser == requestIdentity &&
          _identity(appAuthController.session) == requestIdentity) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              _loadedUser == requestIdentity &&
              _identity(appAuthController.session) == requestIdentity) {
            workspaceThemeController.value = code != null && code.isNotEmpty
                ? workspaceThemeByCode(code)
                : workspaceThemeByCode(defaultWorkspaceThemeCode);
          }
        });
      }
      if (_loadedUser == requestIdentity) {
        userDefaultChartModeNotifier.value = normalizeChartMode(
          profile['defaultChartMode'],
        );
        workspaceButtonMenu.value = menuStyle == null || menuStyle.isEmpty
            ? true
            : menuStyle == menuStyleButton;
        userDefaultViewModeNotifier.value = defaultViewMode == 'CARD'
            ? 'CARD'
            : 'LIST';
      }
    } catch (_) {
      // Profile loading must not block the workspace.
    }
  }

  String _identity(AuthSession? session) =>
      '${session?.userType}:${session?.laooUserId}:${session?.userId}:${session?.username}';

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

Future<bool> showUserProfileDialog(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _UserProfileDialog(),
    ) ??
    false;

void showUserProfileSavedAlert(BuildContext context) {
  OverlayEntry? entry;
  final preset = workspaceThemeController.value;
  void close() {
    entry?.remove();
    entry = null;
  }

  entry = OverlayEntry(
    builder: (_) => Positioned(
      top: 16,
      right: 24,
      child: Theme(
        data: preset.toThemeData(),
        child: AutoDismissMessage(
          message: 'บันทึกข้อมูลส่วนตัวสำเร็จ',
          onClose: close,
        ),
      ),
    ),
  );
  Overlay.of(context).insert(entry!);
}

class _UserProfileDialog extends StatefulWidget {
  const _UserProfileDialog();
  @override
  State<_UserProfileDialog> createState() => _UserProfileDialogState();
}

class _UserProfileDialogState extends State<_UserProfileDialog> {
  final _repo = UserProfileRepository();
  final _username = TextEditingController(
    text: appAuthController.session?.username ?? '',
  );
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _intro = TextEditingController();
  final _aiFrequentLimit = TextEditingController(text: '0');
  final _aiRecentLimit = TextEditingController(text: '0');
  String? _themeCode;
  String? _avatarBase64;
  String? _avatarType;
  String? _avatarName;
  bool _removeAvatar = false;
  bool _loading = true;
  bool _saving = false;
  bool _loadingAvatars = false;
  String? _error;
  late String _originalThemeCode;
  late String _originalMenuStyleCode;
  String _menuStyleCode = menuStyleSlide;
  String _defaultViewMode = 'LIST';
  String _defaultChartMode = 'horizontal';

  @override
  void initState() {
    super.initState();
    _originalThemeCode = workspaceThemeController.value.code;
    _originalMenuStyleCode = workspaceButtonMenu.value
        ? menuStyleButton
        : menuStyleSlide;
    _load();
  }

  @override
  void dispose() {
    _username.dispose();
    _currentPassword.dispose();
    _newPassword.dispose();
    _intro.dispose();
    _aiFrequentLimit.dispose();
    _aiRecentLimit.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final item = await _repo.get();
      if (!mounted) {
        return;
      }
      setState(() {
        _username.text = item['username']?.toString() ?? _username.text;
        _intro.text = item['introduction']?.toString() ?? '';
        _aiFrequentLimit.text =
            item['aiFrequentCommandLimit']?.toString() ?? '0';
        _aiRecentLimit.text = item['aiRecentCommandLimit']?.toString() ?? '0';
        _themeCode =
            item['themeCode']?.toString() ??
            workspaceThemeController.value.code;
        _menuStyleCode =
            item['menuStyleCode']?.toString().toUpperCase() == menuStyleButton
            ? menuStyleButton
            : menuStyleSlide;
        _defaultViewMode =
            item['defaultViewMode']?.toString().toUpperCase() == 'CARD'
            ? 'CARD'
            : 'LIST';
        _defaultChartMode = normalizeChartMode(item['defaultChartMode']);
        _originalMenuStyleCode = _menuStyleCode;
        _avatarBase64 = item['avatarDataBase64']?.toString();
        _avatarType = item['avatarContentType']?.toString();
        _avatarName = item['avatarFileName']?.toString();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _pickImage() async {
    final FilePickerResult? result;
    try {
      result = await pickProfileImage();
    } catch (_) {
      if (mounted) setState(() => _error = 'ไม่สามารถเลือกรูปได้ กรุณาลองใหม่');
      return;
    }
    if (!mounted || result == null) return;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null) {
      setState(() => _error = 'ไม่สามารถอ่านไฟล์รูปได้ กรุณาเลือกไฟล์ใหม่');
      return;
    }
    if (bytes.length > 2 * 1024 * 1024) {
      setState(() => _error = 'รูปโปรไฟล์ต้องมีขนาดไม่เกิน 2 MB');
      return;
    }
    setState(() {
      _error = null;
      _avatarBase64 = base64Encode(bytes);
      _avatarName = file.name;
      _removeAvatar = false;
      _avatarType = switch (file.extension?.toLowerCase()) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'image/jpeg',
      };
    });
  }

  Future<void> _chooseSystemAvatar() async {
    if (_loadingAvatars) return;
    setState(() => _loadingAvatars = true);
    try {
      final sheets = await _repo.avatarCatalog();
      final options = <String, List<Uint8List>>{};
      for (final category in ['people', 'animals', 'landscapes']) {
        final encoded = sheets[category];
        if (encoded is! String) throw StateError('Missing avatar category');
        final codec = await ui.instantiateImageCodec(base64Decode(encoded));
        final frame = await codec.getNextFrame();
        final source = frame.image;
        final images = <Uint8List>[];
        for (var index = 0; index < 20; index++) {
          final width = source.width / 5;
          final height = source.height / 4;
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          final sourceRect = Rect.fromLTWH(
            (index % 5) * width,
            (index ~/ 5) * height,
            width,
            height,
          );
          canvas.drawImageRect(
            source,
            sourceRect,
            const Rect.fromLTWH(0, 0, 160, 160),
            Paint(),
          );
          final image = await recorder.endRecording().toImage(160, 160);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          if (data == null) throw StateError('Unable to read avatar');
          images.add(data.buffer.asUint8List());
        }
        source.dispose();
        codec.dispose();
        options[category] = images;
      }
      if (!mounted) return;
      final selected = await showDialog<Uint8List>(
        context: context,
        builder: (dialog) => DefaultTabController(
          length: 3,
          child: AlertDialog(
            title: const Text('เลือกรูปจากระบบ'),
            content: SizedBox(
              width: 600,
              height: 450,
              child: Column(
                children: [
                  const TabBar(
                    tabs: [
                      Tab(text: 'คน'),
                      Tab(text: 'สัตว์'),
                      Tab(text: 'วิว'),
                    ],
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        for (final category in [
                          'people',
                          'animals',
                          'landscapes',
                        ])
                          GridView.builder(
                            padding: const EdgeInsets.all(12),
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 110,
                                  crossAxisSpacing: 8,
                                  mainAxisSpacing: 8,
                                ),
                            itemCount: 20,
                            itemBuilder: (context, index) => InkWell(
                              onTap: () => Navigator.pop(
                                dialog,
                                options[category]![index],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: Image.memory(
                                  options[category]![index],
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('ปิด'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || selected == null) return;
      setState(() {
        _error = null;
        _avatarBase64 = base64Encode(selected);
        _avatarName = 'system-avatar.png';
        _avatarType = 'image/png';
        _removeAvatar = false;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'โหลดรูปโปรไฟล์ของระบบไม่สำเร็จ กรุณาลองอีกครั้ง',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingAvatars = false);
    }
  }

  void _deleteImage() => setState(() {
    _avatarBase64 = null;
    _avatarType = null;
    _avatarName = null;
    _removeAvatar = true;
  });

  Future<void> _save() async {
    if (_username.text.trim().isEmpty) {
      setState(() => _error = 'กรุณาระบุ Username');
      return;
    }
    final frequent = int.tryParse(_aiFrequentLimit.text.trim());
    final recent = int.tryParse(_aiRecentLimit.text.trim());
    if (appAuthController.isCompanyUser &&
        (frequent == null ||
            recent == null ||
            frequent < 0 ||
            recent < 0 ||
            frequent > 10000 ||
            recent > 10000)) {
      setState(
        () => _error = 'จำนวนคำสั่ง AI ต้องเป็นตัวเลขตั้งแต่ 0 ถึง 10000',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_themeCode != null) {
        workspaceThemeController.value = workspaceThemeByCode(_themeCode!);
      }
      final result = await _repo.save({
        'username': _username.text.trim(),
        'currentPassword': _currentPassword.text,
        'newPassword': _newPassword.text.isEmpty ? null : _newPassword.text,
        'themeCode': _themeCode,
        'menuStyleCode': _isPhone ? menuStyleButton : _menuStyleCode,
        'defaultViewMode': _defaultViewMode,
        'defaultChartMode': _defaultChartMode,
        'introduction': _intro.text.trim(),
        'avatarDataBase64': _avatarBase64,
        'avatarContentType': _avatarType,
        'avatarFileName': _avatarName,
        'removeAvatar': _removeAvatar,
        if (appAuthController.isCompanyUser) 'aiFrequentCommandLimit': frequent,
        if (appAuthController.isCompanyUser) 'aiRecentCommandLimit': recent,
      });
      userProfileAvatarNotifier.value = _avatarBase64 == null
          ? null
          : base64Decode(_avatarBase64!);
      final introduction = _intro.text.trim();
      userProfileIntroductionNotifier.value = introduction.isEmpty
          ? null
          : introduction;
      workspaceButtonMenu.value =
          (_isPhone ? menuStyleButton : _menuStyleCode) == menuStyleButton;
      userDefaultViewModeNotifier.value = _defaultViewMode;
      userDefaultChartModeNotifier.value = _defaultChartMode;
      if (appAuthController.isCompanyUser) aiChatSettingsRevision.value++;
      await appAuthController.updateSessionProfile(
        result['username']?.toString() ?? _username.text.trim(),
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _chooseTheme() async {
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text('เลือกโทนสี'),
        content: SizedBox(
          width: 460,
          child: GridView.builder(
            shrinkWrap: true,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 210,
              mainAxisExtent: 58,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: workspaceThemePresets.length,
            itemBuilder: (_, index) {
              final item = workspaceThemePresets[index];
              return InkWell(
                onTap: () => Navigator.of(context).pop(item.code),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: item.surface,
                    border: Border.all(
                      color: item.code == _themeCode
                          ? item.primary
                          : item.border,
                      width: item.code == _themeCode ? 2 : 1,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: item.primary,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item.name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: item.textPrimary,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('ปิด'),
          ),
        ],
      ),
    );
    if (selected != null && mounted) {
      setState(() => _themeCode = selected);
      workspaceThemeController.value = workspaceThemeByCode(selected);
    }
  }

  void _cancel() {
    workspaceThemeController.value = workspaceThemeByCode(_originalThemeCode);
    workspaceButtonMenu.value = _originalMenuStyleCode == menuStyleButton;
    Navigator.of(context).pop(false);
  }

  bool get _isPhone => MediaQuery.sizeOf(context).width < 600;

  Widget _menuStyleSelector(ThemeData theme) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'รูปแบบเมนู',
        style: TextStyle(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
          fontSize: LaooTypography.validation,
        ),
      ),
      const SizedBox(height: 2),
      Opacity(
        opacity: _isPhone ? 0.55 : 1,
        child: SegmentedButton<String>(
          segments: const [
            ButtonSegment<String>(
              value: menuStyleSlide,
              icon: Icon(Icons.view_sidebar_outlined),
              label: Text('Slide'),
            ),
            ButtonSegment<String>(
              value: menuStyleButton,
              icon: Icon(Icons.dashboard_outlined),
              label: Text('ปุ่มกด'),
            ),
          ],
          selected: {_menuStyleCode},
          onSelectionChanged: _isPhone
              ? null
              : (selected) {
                  final code = selected.first;
                  setState(() => _menuStyleCode = code);
                  workspaceButtonMenu.value = code == menuStyleButton;
                },
        ),
      ),
    ],
  );

  Widget _viewModeSelector(ThemeData theme) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'รูปแบบเริ่มต้นแสดงข้อมูล',
        style: TextStyle(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
          fontSize: LaooTypography.validation,
        ),
      ),
      const SizedBox(height: 4),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(
            value: 'LIST',
            icon: Icon(Icons.view_list_outlined),
            label: Text('List'),
          ),
          ButtonSegment(
            value: 'CARD',
            icon: Icon(Icons.grid_view_outlined),
            label: Text('Card'),
          ),
        ],
        selected: {_defaultViewMode},
        onSelectionChanged: (value) =>
            setState(() => _defaultViewMode = value.first),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = _avatarBase64 == null
        ? null
        : MemoryImage(Uint8List.fromList(base64Decode(_avatarBase64!)));
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      title: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundImage: preview,
            child: preview == null ? const Icon(Icons.person_outline) : null,
          ),
          const SizedBox(width: 12),
          Text('ข้อมูลส่วนตัว', style: LaooTypography.popupTitleStyle),
        ],
      ),
      content: SizedBox(
        width: 760,
        child: _loading
            ? const SizedBox(
                height: 140,
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    if (_error != null) _errorBox(theme),
                    _section(theme, 'ข้อมูลเข้าสู่ระบบ', [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final username = TextField(
                            controller: _username,
                            decoration: const InputDecoration(
                              labelText: 'Username',
                            ),
                          );
                          final current = TextField(
                            controller: _currentPassword,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'Password เดิม',
                            ),
                          );
                          final next = TextField(
                            controller: _newPassword,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'Password ใหม่ (ถ้าต้องการเปลี่ยน)',
                            ),
                          );
                          if (constraints.maxWidth < 600) {
                            return Column(
                              children: [
                                username,
                                const SizedBox(height: 14),
                                current,
                                const SizedBox(height: 14),
                                next,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: username),
                              const SizedBox(width: 12),
                              Expanded(child: current),
                              const SizedBox(width: 12),
                              Expanded(child: next),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          if (constraints.maxWidth < 440) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _viewModeSelector(theme),
                                const SizedBox(height: 14),
                                _menuStyleSelector(theme),
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: _viewModeSelector(theme)),
                              const SizedBox(width: 14),
                              Expanded(child: _menuStyleSelector(theme)),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: _defaultChartMode,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'รูปแบบกราฟเริ่มต้น',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.all(Radius.circular(4)),
                          ),
                        ),
                        items: [
                          for (final mode in chartModes.keys)
                            DropdownMenuItem(
                              value: mode,
                              child: chartModeLabel(mode),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _defaultChartMode = value);
                          }
                        },
                      ),
                    ]),
                    const SizedBox(height: 12),
                    _section(theme, 'การแสดงผลส่วนตัว', [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            radius: 34,
                            backgroundImage: preview,
                            child: preview == null
                                ? Icon(
                                    Icons.person_outline,
                                    color: theme.colorScheme.primary,
                                    size: 30,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'รูปโปรไฟล์',
                                  style: TextStyle(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 10,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: _pickImage,
                                      icon: const Icon(
                                        Icons.photo_camera_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('เลือกรูป'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _loadingAvatars
                                          ? null
                                          : _chooseSystemAvatar,
                                      icon: const Icon(
                                        Icons.account_circle_outlined,
                                        size: 18,
                                      ),
                                      label: Text(
                                        _loadingAvatars
                                            ? 'กำลังโหลดรูป...'
                                            : 'เลือกรูปจากระบบ',
                                      ),
                                    ),
                                    if (preview != null)
                                      OutlinedButton.icon(
                                        onPressed: _deleteImage,
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          size: 18,
                                          color: Colors.red,
                                        ),
                                        label: const Text(
                                          'ลบรูป',
                                          style: TextStyle(color: Colors.red),
                                        ),
                                      ),
                                    OutlinedButton.icon(
                                      onPressed: _chooseTheme,
                                      icon: Icon(
                                        Icons.palette_outlined,
                                        color: theme.colorScheme.primary,
                                      ),
                                      label: const Text('เลือกโทนสี'),
                                    ),
                                    if (appAuthController.isCompanyUser)
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          try {
                                            await showListDisplayDialog(
                                              context,
                                            );
                                          } catch (_) {
                                            if (context.mounted) {
                                              await showDialog<void>(
                                                context: context,
                                                builder: (context) => AlertDialog(
                                                  title: const Text(
                                                    'ไม่สามารถโหลดรายการหน้าจอ',
                                                  ),
                                                  content: const Text(
                                                    'กรุณาตรวจสอบการเชื่อมต่อและสิทธิ์ แล้วลองใหม่',
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                      onPressed: () =>
                                                          Navigator.pop(
                                                            context,
                                                          ),
                                                      child: const Text('ปิด'),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            }
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.view_column_outlined,
                                        ),
                                        label: const Text(
                                          'กำหนดแสดง/จัดเรียงข้อมูล',
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _intro,
                        maxLines: 1,
                        maxLength: 300,
                        decoration: const InputDecoration(
                          labelText: 'ข้อความแนะนำ',
                          counterText: '',
                        ),
                      ),
                      if (appAuthController.isCompanyUser) ...[
                        const SizedBox(height: 14),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            Widget field(
                              TextEditingController controller,
                              String label,
                            ) => TextField(
                              controller: controller,
                              keyboardType: TextInputType.number,
                              maxLength: 5,
                              decoration: InputDecoration(
                                labelText: label,
                                counterText: '',
                                helperText: '0 = ใช้ค่าบริษัท',
                              ),
                            );
                            final frequent = field(
                              _aiFrequentLimit,
                              'จำนวนคำสั่งใช้บ่อยสูงสุด',
                            );
                            final recent = field(
                              _aiRecentLimit,
                              'จำนวนคำสั่งใช้ล่าสุด',
                            );
                            if (constraints.maxWidth < 500) {
                              return Column(
                                children: [
                                  frequent,
                                  const SizedBox(height: 14),
                                  recent,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: frequent),
                                const SizedBox(width: 12),
                                Expanded(child: recent),
                              ],
                            );
                          },
                        ),
                      ],
                    ]),
                  ],
                ),
              ),
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: _saving ? null : _cancel,
          icon: const Icon(Icons.close),
          label: const Text('ยกเลิก'),
        ),
        FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon: const Icon(Icons.save_outlined),
          label: Text(_saving ? 'กำลังบันทึก...' : 'บันทึก'),
        ),
      ],
    );
  }

  Widget _errorBox(ThemeData theme) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Colors.red.shade50,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      _error!,
      style: TextStyle(
        color: theme.colorScheme.error,
        fontSize: LaooTypography.validation,
      ),
    ),
  );

  Widget _section(ThemeData theme, String title, List<Widget> children) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(
            color: theme.colorScheme.primary.withValues(alpha: .28),
          ),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      );
}
