import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laoo/app/theme/workspace_theme_presets.dart';
import 'package:laoo/app/theme/laoo_theme.dart';
import 'package:laoo/app/theme/laoo_typography.dart';

void main() {
  test('standard button themes use the shared height', () {
    for (final theme in [
      LaooTheme.fromKey(LaooThemeKey.green),
      workspaceThemeByCode('STYLE01').toThemeData(),
    ]) {
      for (final style in [
        theme.elevatedButtonTheme.style,
        theme.filledButtonTheme.style,
        theme.outlinedButtonTheme.style,
        theme.textButtonTheme.style,
      ]) {
        expect(
          style!.minimumSize!.resolve({})!.height,
          LaooTypography.buttonHeight,
        );
        expect(
          style.maximumSize!.resolve({})!.height,
          LaooTypography.buttonHeight,
        );
      }
    }
  });
  test('workspace theme codes remain unique', () {
    final codes = workspaceThemePresets.map((preset) => preset.code).toList();

    expect(codes.toSet(), hasLength(codes.length));
  });

  test(
    'workspace theme controller keeps the profile/API selection in memory',
    () async {
      final controller = WorkspaceThemeController();

      await controller.initialize();
      expect(controller.value.code, 'STYLE32');

      final profileTheme = workspaceThemeByCode('STYLE40');
      await controller.save(profileTheme);

      expect(controller.value, same(profileTheme));
    },
  );

  test('unknown profile theme code falls back to Teal Blue', () {
    expect(workspaceThemeByCode('STYLE41').code, 'STYLE32');
  });

  test('ThemeData follows each workspace preset', () {
    for (final code in ['STYLE31', 'STYLE21']) {
      final preset = workspaceThemeByCode(code);
      final theme = preset.toThemeData();

      expect(theme.colorScheme.primary, preset.primary);
      expect(
        theme.scaffoldBackgroundColor,
        preset.isDark ? preset.background : const Color(0xFFF8F9FB),
      );
      expect(theme.colorScheme.surface, preset.surface);
      expect(
        theme.brightness,
        preset.isDark ? Brightness.dark : Brightness.light,
      );
      expect(theme.dialogTheme.backgroundColor, Colors.white);
      expect(theme.dialogTheme.surfaceTintColor, Colors.transparent);
      expect(theme.dialogTheme.iconColor, Colors.black);
      expect(theme.dialogTheme.titleTextStyle?.color, Colors.black);

      final shape = theme.dialogTheme.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(4));
      expect(shape.side, BorderSide.none);
    }
  });
}
