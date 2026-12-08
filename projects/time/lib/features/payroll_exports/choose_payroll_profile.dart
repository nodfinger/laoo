import 'package:flutter/material.dart';
import '../time/time_feature_host.dart';

Future<int?> choosePayrollProfile(BuildContext context, List profiles) async {
  int? selected = profiles.length == 1 ? profiles.first['id'] as int : null;
  return showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => TimeActionDialog(
        title: 'ส่งออกไประบบเงินเดือน',
        icon: Icons.file_download_outlined,
        content: SizedBox(
          width: 740,
          child: profiles.isEmpty
              ? const Text('ไม่มีรูปแบบส่งออกสำหรับหน้าจอนี้')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in profiles)
                      Column(
                        children: [
                          ListTile(
                            title: Text(p['name']),
                            selected: selected == p['id'],
                            leading: Icon(
                              selected == p['id']
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              color: Theme.of(ctx).colorScheme.primary,
                            ),
                            onTap: () =>
                                update(() => selected = p['id'] as int),
                          ),
                          Divider(
                            height: 1,
                            thickness: .6,
                            color: timeUiTokens.workspace.borderColor,
                          ),
                        ],
                      ),
                  ],
                ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ปิด'),
          ),
          FilledButton(
            onPressed: selected == null
                ? null
                : () => Navigator.pop(ctx, selected),
            child: const Text('ส่งออก'),
          ),
        ],
      ),
    ),
  );
}
