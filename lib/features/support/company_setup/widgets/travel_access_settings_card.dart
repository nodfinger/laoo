import 'package:flutter/material.dart';
import '../../../../core/api/api_client.dart';
import '../../../company/ocr/business_card_ocr_ui.dart';

class TravelAccessSettingsCard extends StatefulWidget {
  const TravelAccessSettingsCard({super.key});
  @override
  TravelAccessSettingsCardState createState() =>
      TravelAccessSettingsCardState();
}

class TravelAccessSettingsCardState extends State<TravelAccessSettingsCard> {
  final _api = ApiClient();
  Map<String, dynamic> _values = {};
  bool _loading = true, _saving = false, _canEdit = false, _dirty = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = await _api.get(
        '/api/company/travel-settings/global-access',
      );
      if (result is! Map || result['policy'] is! Map) {
        throw StateError('Invalid policy');
      }
      if (!mounted) return;
      setState(() {
        _values = Map<String, dynamic>.from(result['policy'] as Map);
        _canEdit = result['canEdit'] == true;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'โหลดเงื่อนไขการเข้าถึงไม่ได้ กรุณาตรวจสอบสิทธิ์และลองใหม่';
        });
      }
    }
  }

  Future<void> saveIfChanged() async {
    if (!_dirty) return;
    if (!_canEdit || _loading || _error != null) {
      throw StateError('ไม่สามารถบันทึกเงื่อนไขการเข้าถึงได้');
    }
    for (final prefix in ['view', 'edit', 'delete']) {
      final scope = _values['${prefix}Scope'];
      if (!['SELF', 'DEPARTMENT', 'DIVISION'].contains(scope)) {
        throw StateError('กรุณาเลือกขอบเขตการเข้าถึงทั้งสามรายการ');
      }
    }
    setState(() => _saving = true);
    try {
      await _api.put(
        '/api/company/travel-settings/global-access',
        body: _values,
      );
      _dirty = false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _part(String title, String prefix) {
    final scope = _values['${prefix}Scope'] as String? ?? 'SELF';
    final enabled = _canEdit && !_saving;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('$prefix-$scope'),
          initialValue: ['SELF', 'DEPARTMENT', 'DIVISION'].contains(scope) ? scope : null,
          hint: const Text('กรุณาเลือกขอบเขต'),
          isExpanded: true,
          decoration: ocrInput(context, 'ขอบเขตข้อมูล'),
          items: const [
            DropdownMenuItem(value: 'SELF', child: Text('เฉพาะของตัวเอง')),
            DropdownMenuItem(value: 'DEPARTMENT', child: Text('ภายในแผนก')),
            DropdownMenuItem(value: 'DIVISION', child: Text('ภายในฝ่าย')),
          ],
          onChanged: !enabled
              ? null
              : (v) => setState(() {
                  _values['${prefix}Scope'] = v;
                  if (v == 'SELF') {
                    _values['${prefix}Staff'] = false;
                    _values['${prefix}ExcludeSupervisorOwned'] = false;
                    _values['${prefix}Head'] = false;
                    _values['${prefix}Manager'] = false;
                  } else if (v == 'DIVISION') {
                    _values['${prefix}Head'] = false;
                  }
                  _dirty = true;
                }),
        ),
        Wrap(
          children: [
            for (final (field, label, allowed) in [
              ('Staff', prefix == 'view' ? 'เจ้าหน้าที่เข้าถึงได้' : prefix == 'edit' ? 'เจ้าหน้าที่แก้ไขได้' : 'เจ้าหน้าที่ลบได้', scope != 'SELF'),
              ('ExcludeSupervisorOwned', 'ไม่อนุญาตให้เข้าถึงของหัวหน้า/ผู้จัดการ', scope != 'SELF' && _values['${prefix}Staff'] == true),
              ('Head', prefix == 'view' ? 'หัวหน้าแผนกเข้าถึงได้' : prefix == 'edit' ? 'หัวหน้าแผนกแก้ไขได้' : 'หัวหน้าแผนกลบได้', scope == 'DEPARTMENT'),
              ('Manager', prefix == 'view' ? 'ผู้จัดการเข้าถึงได้' : prefix == 'edit' ? 'ผู้จัดการแก้ไขได้' : 'ผู้จัดการลบได้', scope != 'SELF'),
            ])
              InkWell(
                onTap: enabled && allowed
                    ? () => setState(() { _values['$prefix$field'] = _values['$prefix$field'] != true; if (field == 'Staff' && _values['$prefix$field'] != true) _values['${prefix}ExcludeSupervisorOwned'] = false; _dirty = true; })
                    : null,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Checkbox(
                    value: allowed && _values['$prefix$field'] == true,
                    onChanged: enabled && allowed
                        ? (value) => setState(() { _values['$prefix$field'] = value == true; if (field == 'Staff' && value != true) _values['${prefix}ExcludeSupervisorOwned'] = false; _dirty = true; })
                        : null,
                  ),
                  Text(label),
                ]),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Text(_error!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('หมายเหตุ'),
        const Wrap(
          spacing: 24,
          runSpacing: 4,
          children: [
            Text('1. เฉพาะของตัวเอง : คนอื่นไม่มีสิทธิ์'),
            Text('ภายในแผนก : ทุกคนในแผนก'),
            Text('ภายในฝ่าย : ทุกคนในฝ่าย'),
          ],
        ),
        const Text('2. กรณีในฝ่าย : หัวหน้าไม่มีสิทธิ์ดำเนินการ ต้องเป็น ผจก.เท่านั้น'),
        const Text('การเข้าถึงขึ้นอยู่กับสิทธิ์เมนูและขอบเขตที่เลือก'),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth >= 720 ? (constraints.maxWidth - 32) / 3 : constraints.maxWidth;
          return Wrap(spacing: 16, runSpacing: 16, children: [
            SizedBox(width: width, child: _part('การแสดงข้อมูล', 'view')),
            SizedBox(width: width, child: _part('การแก้ไขข้อมูล', 'edit')),
            SizedBox(width: width, child: _part('การลบข้อมูล', 'delete')),
          ]);
        }),
      ],
    );
  }
}
