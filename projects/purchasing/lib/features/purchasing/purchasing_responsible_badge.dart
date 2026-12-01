import 'package:flutter/material.dart';

class PurchasingResponsibleBadge extends StatelessWidget {
  const PurchasingResponsibleBadge({
    required this.future,
    this.topPadding = 6,
    this.alignment = WrapAlignment.start,
    super.key,
  });
  final Future<dynamic> future;
  final double topPadding;
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: future,
    builder: (context, snapshot) {
      final data = snapshot.data;
      if (data is! Map || data['items'] is! List)
        return const SizedBox.shrink();
      final people = (data['items'] as List).whereType<Map>().toList();
      if (people.isEmpty) return const SizedBox.shrink();
      final color = Theme.of(context).colorScheme.primary;
      return Padding(
        padding: EdgeInsets.only(top: topPadding),
        child: Wrap(
          alignment: alignment,
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('ผู้รับผิดชอบ', style: Theme.of(context).textTheme.bodySmall),
            for (final person in people)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '${person['name'] ?? ''}${'${person['nickname'] ?? ''}'.trim().isEmpty ? '' : ' (${person['nickname']})'}',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: color),
                ),
              ),
          ],
        ),
      );
    },
  );
}
