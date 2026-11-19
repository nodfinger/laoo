import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/api/api_exception.dart';
import '../../../../core/auth/app_auth_controller.dart';
import '../../../../core/auth/auth_session.dart';
import '../../../../core/auth/auth_storage.dart';
import '../../../../core/company_setup/company_setup_controller.dart';
import '../../../../core/platform/window_title_service.dart';
import '../../../../core/widgets/timed_snack_bar.dart';

class IntranetLoginForm extends StatefulWidget {
  const IntranetLoginForm({
    super.key,
    required this.onSuccess,
    this.compact = false,
    this.login,
    this.alertDuration,
  });
  final ValueChanged<bool> onSuccess;
  final bool compact;
  final Duration? alertDuration;
  final Future<AuthSession> Function({
    required String username,
    required String password,
    required bool rememberLogin,
  })?
  login;
  @override
  State<IntranetLoginForm> createState() => _IntranetLoginFormState();
}

class _IntranetLoginFormState extends State<IntranetLoginForm> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _remember = true, _submitting = false, _obscure = true;

  @override
  void initState() {
    super.initState();
    _usernameFocus.addListener(_focusChanged);
    _passwordFocus.addListener(_focusChanged);
    _restore();
  }

  void _focusChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _restore() async {
    final username = await AuthStorage().readRememberedUsername();
    if (mounted && _username.text.isEmpty && username != null) {
      _username.text = username;
    }
  }

  Future<void> _submit() async {
    if (_submitting || !(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
    });
    try {
      final session = await (widget.login ?? appAuthController.login)(
        username: _username.text.trim(),
        password: _password.text,
        rememberLogin: _remember,
      );
      await companySetupController.load();
      WindowTitleService.setTitle(companySetupController.appTitle);
      TextInput.finishAutofillContext(shouldSave: _remember);
      if (!mounted) return;
      widget.onSuccess(session.userType == 'LAOO_SUPPORT');
    } on ApiException catch (e) {
      if (mounted) {
        final message = switch (e.statusCode) {
          401 => 'ไม่พบชื่อผู้ใช้งานหรือรหัสผ่านไม่ถูกต้อง',
          403 => 'ผู้ใช้งานไม่มีสิทธิ์เข้าสู่ระบบนี้',
          404 => 'ไม่พบข้อมูลผู้ใช้งานหรือระบบที่ต้องการ',
          _ => 'เข้าสู่ระบบไม่สำเร็จ กรุณาลองอีกครั้ง',
        };
        showTimedSnackBar(
          context,
          message: message,
          error: true,
          duration: widget.alertDuration,
        );
      }
    } catch (_) {
      if (mounted) {
        showTimedSnackBar(
          context,
          message: 'เข้าสู่ระบบไม่สำเร็จ กรุณาลองอีกครั้ง',
          error: true,
          duration: widget.alertDuration,
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _forgotPassword() async {
    final controller = TextEditingController(text: _username.text.trim());
    final username = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ลืมรหัสผ่าน'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'ชื่อผู้ใช้งาน'),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('ส่งคำขอ'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    if (!mounted || username == null || username.trim().isEmpty) return;
    try {
      await appAuthController.requestPasswordReset(username: username.trim());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ระบบส่งคำแนะนำการตั้งรหัสผ่านใหม่ไปยัง Email แล้ว'),
          ),
        );
      }
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ส่งคำขอไม่สำเร็จ กรุณาลองอีกครั้ง')),
        );
      }
    }
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.compact
      ? Form(
          key: _form,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Transform.translate(
                  offset: const Offset(0, 4),
                  child: SizedBox(
                    width: 150,
                    child: TextFormField(
                      controller: _username,
                      focusNode: _usernameFocus,
                      enabled: !_submitting,
                      autofillHints: const [AutofillHints.username],
                      decoration: InputDecoration(
                        hintText: _usernameFocus.hasFocus
                            ? null
                            : 'ชื่อผู้ใช้งาน',
                        isDense: true,
                        constraints: const BoxConstraints(minHeight: 48),
                        prefixIcon: const Icon(Icons.person_outline, size: 20),
                        border: const OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(4)),
                        ),
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'ระบุชื่อผู้ใช้'
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Transform.translate(
                  offset: const Offset(0, 4),
                  child: SizedBox(
                    width: 180,
                    child: TextFormField(
                      controller: _password,
                      focusNode: _passwordFocus,
                      enabled: !_submitting,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.password],
                      decoration: InputDecoration(
                        hintText: _passwordFocus.hasFocus ? null : 'รหัสผ่าน',
                        isDense: true,
                        constraints: const BoxConstraints(minHeight: 48),
                        prefixIcon: const Icon(Icons.lock_outline, size: 20),
                        suffixIcon: IconButton(
                          tooltip: _obscure ? 'แสดงรหัสผ่าน' : 'ซ่อนรหัสผ่าน',
                          onPressed: _submitting
                              ? null
                              : () => setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 20,
                          ),
                        ),
                        border: const OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(4)),
                        ),
                      ),
                      validator: (v) =>
                          v == null || v.isEmpty ? 'ระบุรหัสผ่าน' : null,
                      onFieldSubmitted: (_) => _submit(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                      minimumSize: const Size(0, 48),
                      fixedSize: const Size.fromHeight(48),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed: _submitting ? null : _submit,
                    child: const Text('เข้าสู่ระบบ'),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                      minimumSize: const Size(0, 48),
                      fixedSize: const Size.fromHeight(48),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed: _submitting ? null : _forgotPassword,
                    child: const Text('ลืมรหัส'),
                  ),
                ),
              ],
            ),
          ),
        )
      : Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Form(
              key: _form,
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Image.asset(
                        'assets/images/ryp_login_logo.png',
                        width: 100,
                        height: 100,
                        fit: BoxFit.contain,
                        semanticLabel: 'Royal Plus',
                      ),
                    ),
                    const SizedBox(height: 5),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: SvgPicture.asset(
                          'assets/images/ryp_value_th.svg',
                          width: 260,
                          fit: BoxFit.contain,
                          semanticsLabel: 'Royal Plus values',
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'เข้าสู่ระบบ',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'ชื่อผู้ใช้งาน',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _username,
                      enabled: !_submitting,
                      autofillHints: const [AutofillHints.username],
                      decoration: const InputDecoration(
                        hintText: 'กรอก Username',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'กรุณาระบุชื่อผู้ใช้งาน'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'รหัสผ่าน',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _password,
                      enabled: !_submitting,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.password],
                      decoration: InputDecoration(
                        hintText: 'กรอก Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (value) => value == null || value.isEmpty
                          ? 'กรุณาระบุรหัสผ่าน'
                          : null,
                      onFieldSubmitted: (_) => _submit(),
                    ),
                    Row(
                      children: [
                        Checkbox(
                          value: _remember,
                          onChanged: _submitting
                              ? null
                              : (value) =>
                                    setState(() => _remember = value == true),
                        ),
                        const Expanded(
                          child: Text(
                            'จำการเข้าสู่ระบบ',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        TextButton(
                          onPressed: _submitting ? null : _forgotPassword,
                          child: const Text('ลืมรหัสผ่าน?'),
                        ),
                      ],
                    ),
                    SizedBox(
                      height: 50,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        onPressed: _submitting ? null : _submit,
                        icon: const Icon(Icons.login),
                        label: Text(
                          _submitting ? 'กำลังเข้าสู่ระบบ' : 'เข้าสู่ระบบ',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
}
