import 'package:flutter/material.dart';

/// Four-column desktop layout; older two-zone layouts are mapped on read.
class IntranetPublicGrid extends StatelessWidget {
  const IntranetPublicGrid({
    super.key,
    required this.blocks,
    required this.builder,
  });
  final List<Map<String, dynamic>> blocks;
  final Widget Function(int, Map<String, dynamic>) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth <= 600) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < blocks.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: builder(i, blocks[i]),
              ),
          ],
        );
      }
      const gap = 8.0;
      final unit = (box.maxWidth - gap * 3) / 4;
      final rows = <List<Widget>>[];
      var row = <Widget>[];
      var used = 0;
      for (var i = 0; i < blocks.length; i++) {
        final block = blocks[i];
        final width =
            ((block['width'] as num?)?.toInt() ??
                    (block['zone'] == 'SIDE' ? 1 : 3))
                .clamp(1, 4);
        final requested = (block['column'] as num?)?.toInt().clamp(
          1,
          5 - width,
        );
        var start = requested ?? used + 1;
        if (start <= used || start + width > 5) {
          if (row.isNotEmpty) rows.add(row);
          row = <Widget>[];
          used = 0;
          start = requested ?? 1;
        }
        final empty = start - used - 1;
        if (empty > 0) row.add(SizedBox(width: empty * (unit + gap)));
        row.add(
          SizedBox(
            width: unit * width + gap * (width - 1),
            child: builder(i, block),
          ),
        );
        used = start + width - 1;
        if (used < 4) row.add(const SizedBox(width: gap));
      }
      if (row.isNotEmpty) rows.add(row);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: gap),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: r,
              ),
            ),
        ],
      );
    },
  );
}
