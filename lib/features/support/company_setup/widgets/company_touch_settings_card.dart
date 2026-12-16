import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/api/api_client.dart';

class CompanyTouchSettingsCard extends StatefulWidget {
  const CompanyTouchSettingsCard({super.key, required this.canEdit});
  final bool canEdit;

  @override
  State<CompanyTouchSettingsCard> createState() => CompanyTouchSettingsCardState();
}

class CompanyTouchSettingsCardState extends State<CompanyTouchSettingsCard> {
  final api = ApiClient();
  final width = TextEditingController();
  int percent = 20;
  String tone = 'light';
  double previewWidth = 500;
  bool loading = true;
  bool saving = false;
  bool allowed = false;
  String? error;
  int? savedWidth;
  int? savedPercent;
  String? savedTone;

  bool get isDirty => savedWidth != null &&
      (int.tryParse(width.text) != savedWidth || percent != savedPercent || tone != savedTone);

  bool get isValid {
    final value = int.tryParse(width.text);
    return !isDirty || (value != null && value >= 1 && value <= 10000);
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      final data = await api.get('/api/company/touch-settings') as Map;
      if (!mounted) return;
      setState(() {
        width.text = '${data['touchWidth']}';
        percent = data['fontIncrease'] as int;
        tone = data['touchTheme'] as String;
        allowed = data['canEdit'] == true;
        savedWidth = data['touchWidth'] as int;
        savedPercent = percent;
        savedTone = tone;
        loading = false;
      });
    } catch (_) {
      if (mounted) setState(() { error = 'โหลดข้อมูลไม่สำเร็จ'; loading = false; });
    }
  }

  Future<void> saveIfChanged() async {
    if (!isDirty) return;
    final value = int.tryParse(width.text);
    if (!isValid || !widget.canEdit || !allowed) throw StateError('Invalid touch settings');
    final submittedPercent = percent;
    final submittedTone = tone;
    setState(() => saving = true);
    try {
      await api.put('/api/company/touch-settings', body: {
        'touchWidth': value, 'fontIncrease': submittedPercent, 'touchTheme': submittedTone,
      });
      savedWidth = value;
      savedPercent = submittedPercent;
      savedTone = submittedTone;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    width.dispose();
    api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) return TextButton(onPressed: load, child: Text('$error · ลองใหม่'));
    final enabled = widget.canEdit && allowed && !saving;
    final touch = previewWidth < (int.tryParse(width.text) ?? 600);
    final dark = touch && tone == 'dark';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 16, runSpacing: 16, children: [
        SizedBox(width: 320, child: TextField(
          controller: width, enabled: enabled, keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'ความกว้างหน้าจอสำหรับโหมดสัมผัส (px) *', border: OutlineInputBorder()),
        )),
        SizedBox(width: 320, child: DropdownButtonFormField<int>(
          initialValue: percent,
          decoration: const InputDecoration(labelText: 'เพิ่มขนาดอักษรในโหมดสัมผัส', border: OutlineInputBorder()),
          items: [for (final value in [10, 20, 30, 40, 50]) DropdownMenuItem(value: value, child: Text('$value%'))],
          onChanged: enabled ? (value) => setState(() => percent = value!) : null,
        )),
        SizedBox(width: 320, child: DropdownButtonFormField<String>(
          initialValue: tone,
          decoration: const InputDecoration(labelText: 'รูปแบบหน้าเมนูระบบสัมผัส', border: OutlineInputBorder()),
          items: const [DropdownMenuItem(value: 'light', child: Text('โทนขาว')), DropdownMenuItem(value: 'dark', child: Text('โทนดำ'))],
          onChanged: enabled ? (value) => setState(() => tone = value!) : null,
        )),
      ]),
      const SizedBox(height: 18),
      const Text('เมื่อความกว้างหน้าจอน้อยกว่าค่าที่กำหนด ระบบจะใช้โหมดสัมผัสและเพิ่มขนาดอักษรตามเปอร์เซ็นต์ที่เลือก'),
      const SizedBox(height: 24),
      const Text('ตัวอย่างการแสดงผล', style: TextStyle(fontWeight: FontWeight.w700)),
      Row(children: [
        const Text('ทดลองความกว้าง'),
        Expanded(child: Slider(value: previewWidth, min: 320, max: 1000, onChanged: (value) => setState(() => previewWidth = value))),
        Text('${previewWidth.round()} px'),
      ]),
      Container(
        width: previewWidth, padding: const EdgeInsets.all(16),
        color: dark ? const Color(0xff182322) : const Color(0xffeef3f4),
        child: DefaultTextStyle(
          style: TextStyle(color: dark ? Colors.white : Colors.black87, fontSize: touch ? 16 * (1 + percent / 100) : 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(touch ? 'โหมดสัมผัส · เพิ่มอักษร $percent%' : 'โหมดปกติ'),
            const SizedBox(height: 12),
            const Text('เมนูระบบ'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final item in [('ระบบตรวจคุณภาพ', Icons.fact_check_outlined), ('ระบบการผลิต', Icons.settings_outlined)])
                SizedBox.square(
                  dimension: 130,
                  child: Material(
                    color: dark
                        ? const Color(0xff263e3a)
                        : Theme.of(context).colorScheme.primary.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {},
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(item.$2, size: 36,
                              color: dark ? const Color(0xff65d9b9) : Theme.of(context).colorScheme.primary),
                            const SizedBox(height: 12),
                            Text(item.$1, textAlign: TextAlign.center,
                              style: TextStyle(
                                color: dark ? Colors.white : Theme.of(context).colorScheme.onSurface,
                                fontSize: 14, fontWeight: FontWeight.w600,
                              )),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    ]);
  }
}
