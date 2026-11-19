import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;

@immutable
class LaooWorkspaceUiTokens {
  const LaooWorkspaceUiTokens({
    required this.contentMargin,
    required this.cardPadding,
    required this.sectionSpacing,
    required this.captionFilterSpacing,
    required this.itemSpacing,
    required this.radius,
    required this.compactBreakpoint,
    required this.paginationHeight,
    required this.captionStyle,
    required this.sectionStyle,
    required this.inputStyle,
    required this.tableStyle,
    required this.buttonStyle,
    required this.buttonHeight,
    required this.primaryColor,
    required this.borderColor,
    required this.backgroundColor,
    this.surfaceColor = Colors.white,
    this.paginationButtonSize = 36,
    this.dialogInsetPadding = 24,
    this.popupHeaderMinHeight = 48,
    this.popupFieldSpacing = 14,
    this.popupMaxWidth = 480,
  });

  final EdgeInsets contentMargin;
  final EdgeInsets cardPadding;
  final double sectionSpacing;
  final double captionFilterSpacing;
  final double itemSpacing;
  final double radius;
  final double compactBreakpoint;
  final double paginationHeight;
  final TextStyle captionStyle;
  final TextStyle sectionStyle;
  final TextStyle inputStyle;
  final TextStyle tableStyle;
  final TextStyle buttonStyle;
  final double buttonHeight;
  final Color primaryColor;
  final Color borderColor;
  final Color backgroundColor;
  final Color surfaceColor;
  final double paginationButtonSize;
  final double dialogInsetPadding;
  final double popupHeaderMinHeight;
  final double popupFieldSpacing;
  final double popupMaxWidth;
}

class LaooSurfaceCard extends StatelessWidget {
  const LaooSurfaceCard({
    required this.tokens,
    required this.child,
    this.padding,
    super.key,
  });

  final LaooWorkspaceUiTokens tokens;
  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    elevation: 0,
    color: tokens.surfaceColor,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.radius),
    ),
    child: Padding(padding: padding ?? tokens.cardPadding, child: child),
  );
}

typedef LaooFavoriteButtonBuilder =
    Widget Function(BuildContext context, String menuKey);
typedef LaooMenuIconBuilder =
    Widget Function(BuildContext context, String menuKey, Color color);

class LaooWorkspaceFavoriteScope extends InheritedWidget {
  const LaooWorkspaceFavoriteScope({
    required this.activeMenu,
    required this.favoriteButtonBuilder,
    this.menuIconBuilder,
    required super.child,
    super.key,
  });

  final String? activeMenu;
  final LaooFavoriteButtonBuilder favoriteButtonBuilder;
  final LaooMenuIconBuilder? menuIconBuilder;

  static LaooWorkspaceFavoriteScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LaooWorkspaceFavoriteScope>();

  static Widget? buttonOf(BuildContext context, {String? menuKey}) {
    final scope = maybeOf(context);
    final key = (menuKey ?? scope?.activeMenu)?.trim();
    if (scope == null || key == null || key.isEmpty || key == 'home') {
      return null;
    }
    return scope.favoriteButtonBuilder(context, key);
  }

  static Widget? menuIconOf(
    BuildContext context, {
    required String? menuKey,
    required Color color,
  }) {
    final scope = maybeOf(context);
    final key = menuKey?.trim();
    if (scope == null ||
        scope.menuIconBuilder == null ||
        key == null ||
        key.isEmpty) {
      return null;
    }
    return scope.menuIconBuilder!(context, key, color);
  }

  @override
  bool updateShouldNotify(LaooWorkspaceFavoriteScope oldWidget) =>
      activeMenu != oldWidget.activeMenu ||
      favoriteButtonBuilder != oldWidget.favoriteButtonBuilder ||
      menuIconBuilder != oldWidget.menuIconBuilder;
}

class LaooPageMenuIcon extends StatelessWidget {
  const LaooPageMenuIcon({
    required this.menuKey,
    required this.color,
    this.size = 24,
    this.fallback,
    super.key,
  });

  final String? menuKey;
  final Color color;
  final double size;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) =>
      LaooWorkspaceFavoriteScope.menuIconOf(
        context,
        menuKey: menuKey,
        color: color,
      ) ??
      fallback ??
      Icon(Icons.apps_outlined, size: size, color: color);
}

class LaooPageFavoriteButton extends StatelessWidget {
  const LaooPageFavoriteButton({this.menuKey, this.spacing = 6, super.key});

  final String? menuKey;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final button = LaooWorkspaceFavoriteScope.buttonOf(
      context,
      menuKey: menuKey,
    );
    if (button == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(left: spacing),
      child: button,
    );
  }
}

class LaooCaptionCard extends StatelessWidget {
  const LaooCaptionCard({
    required this.tokens,
    required this.caption,
    this.leading,
    this.trailing,
    this.favoriteKey,
    super.key,
  });

  final LaooWorkspaceUiTokens tokens;
  final String caption;
  final Widget? leading;
  final Widget? trailing;
  final String? favoriteKey;

  @override
  Widget build(BuildContext context) {
    final activeMenu = LaooWorkspaceFavoriteScope.maybeOf(context)?.activeMenu;
    final menuKey = favoriteKey ?? activeMenu;
    final menuIcon = LaooWorkspaceFavoriteScope.menuIconOf(
      context,
      menuKey: menuKey,
      color: tokens.primaryColor,
    );
    final captionIcon = menuIcon ?? leading;
    return LaooSurfaceCard(
      tokens: tokens,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: LayoutBuilder(
        builder: (context, constraints) => ConstrainedBox(
          constraints: BoxConstraints(minHeight: tokens.popupHeaderMinHeight),
          child: constraints.maxWidth < 420 && trailing != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (captionIcon != null) ...[
                          captionIcon,
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            caption,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: tokens.captionStyle,
                          ),
                        ),
                        LaooPageFavoriteButton(menuKey: menuKey),
                      ],
                    ),
                    SizedBox(height: tokens.itemSpacing),
                    Align(alignment: Alignment.centerRight, child: trailing),
                  ],
                )
              : Row(
                  children: [
                    if (captionIcon != null) ...[
                      captionIcon,
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              caption,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tokens.captionStyle,
                            ),
                          ),
                          LaooPageFavoriteButton(menuKey: menuKey),
                        ],
                      ),
                    ),
                    if (trailing != null) ...[
                      SizedBox(width: tokens.itemSpacing),
                      trailing!,
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class LaooFilterCard extends StatelessWidget {
  const LaooFilterCard({required this.tokens, required this.child, super.key});

  final LaooWorkspaceUiTokens tokens;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      LaooSurfaceCard(tokens: tokens, child: child);
}

class LaooTableCard extends StatelessWidget {
  const LaooTableCard({required this.tokens, required this.child, super.key});

  final LaooWorkspaceUiTokens tokens;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      LaooSurfaceCard(tokens: tokens, padding: EdgeInsets.zero, child: child);
}

abstract final class LaooWorkspaceTableColumns {
  static const double idWidth = 56;

  static const DataColumn id = DataColumn(
    label: Text('ID'),
    columnWidth: FixedColumnWidth(idWidth),
  );
}

/// A full-width operational table with the row dividers and dimensions used by
/// the Center registries. It keeps wide tables horizontally scrollable while
/// preserving the available workspace width for normal desktop lists.
class LaooWorkspaceDataTable extends StatefulWidget {
  const LaooWorkspaceDataTable({
    required this.tokens,
    required this.columns,
    required this.rows,
    this.headingRowColor,
    this.headingTextStyle,
    this.dataTextStyle,
    super.key,
  });

  final LaooWorkspaceUiTokens tokens;
  final List<DataColumn> columns;
  final List<DataRow> rows;
  final WidgetStateProperty<Color?>? headingRowColor;
  final TextStyle? headingTextStyle;
  final TextStyle? dataTextStyle;

  @override
  State<LaooWorkspaceDataTable> createState() => _LaooWorkspaceDataTableState();
}

class _LaooWorkspaceDataTableState extends State<LaooWorkspaceDataTable> {
  final ScrollController _horizontalController = ScrollController();

  @override
  void dispose() {
    _horizontalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Theme(
      data: Theme.of(context).copyWith(dividerColor: widget.tokens.borderColor),
      child: Scrollbar(
        controller: _horizontalController,
        thumbVisibility: true,
        notificationPredicate: (notification) =>
            notification.metrics.axis == Axis.horizontal,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            dragDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.stylus,
              PointerDeviceKind.trackpad,
            },
          ),
          child: SingleChildScrollView(
            controller: _horizontalController,
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: SizedBox(
                height: constraints.maxHeight,
                child: SingleChildScrollView(
                  child: DataTable(
                    headingRowHeight: 56,
                    dataRowMinHeight: 48,
                    dataRowMaxHeight: 56,
                    horizontalMargin: 14,
                    columnSpacing: 20,
                    dividerThickness: .6,
                    border: TableBorder(
                      horizontalInside: BorderSide(
                        color: widget.tokens.borderColor,
                        width: .6,
                      ),
                      bottom: BorderSide(
                        color: widget.tokens.borderColor,
                        width: .6,
                      ),
                    ),
                    headingRowColor:
                        widget.headingRowColor ??
                        WidgetStatePropertyAll(
                          widget.tokens.primaryColor.withValues(alpha: .12),
                        ),
                    dataRowColor: WidgetStatePropertyAll(
                      widget.tokens.surfaceColor,
                    ),
                    headingTextStyle:
                        widget.headingTextStyle ??
                        widget.tokens.tableStyle.copyWith(
                          color: widget.tokens.primaryColor,
                          fontWeight: FontWeight.w700,
                        ),
                    dataTextStyle:
                        widget.dataTextStyle ?? widget.tokens.tableStyle,
                    columns: widget.columns,
                    rows: widget.rows,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class LaooListCardToggle extends StatelessWidget {
  const LaooListCardToggle({
    required this.tokens,
    required this.cards,
    required this.onChanged,
    super.key,
  });

  final LaooWorkspaceUiTokens tokens;
  final bool cards;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'สลับ Card/List',
    color: tokens.primaryColor,
    style: IconButton.styleFrom(
      fixedSize: const Size.square(48),
      backgroundColor: tokens.primaryColor.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radius),
      ),
    ),
    onPressed: () => onChanged(!cards),
    icon: Icon(cards ? Icons.view_list : Icons.grid_view),
  );
}

class LaooActionDialog extends StatelessWidget {
  const LaooActionDialog({
    required this.tokens,
    required this.icon,
    required this.title,
    required this.content,
    required this.actions,
    this.width = 480,
    this.maxWidth,
    this.headerDividerGap = 0,
    this.headerTopInset = 0,
    this.leadingActions = const [],
    super.key,
  });

  final LaooWorkspaceUiTokens tokens;
  final IconData icon;
  final String title;
  final Widget content;
  final List<Widget> actions;
  final double width;
  final double? maxWidth;
  final double headerDividerGap;
  final double headerTopInset;
  final List<Widget> leadingActions;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.radius),
    );
    final popupTheme = Theme.of(context).copyWith(
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: Size(100, tokens.buttonHeight),
          maximumSize: Size(double.infinity, tokens.buttonHeight),
          shape: shape,
          textStyle: tokens.buttonStyle,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: Size(84, tokens.buttonHeight),
          maximumSize: Size(double.infinity, tokens.buttonHeight),
          shape: shape,
          textStyle: tokens.buttonStyle,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: Size(84, tokens.buttonHeight),
          maximumSize: Size(double.infinity, tokens.buttonHeight),
          shape: shape,
          textStyle: tokens.buttonStyle,
        ),
      ),
    );
    final media = MediaQuery.of(context);
    final availableHeight =
        media.size.height -
        media.viewInsets.vertical -
        media.viewPadding.vertical -
        (tokens.dialogInsetPadding * 2);
    final effectiveWidth = width
        .clamp(0, maxWidth ?? tokens.popupMaxWidth)
        .toDouble();
    return Theme(
      data: popupTheme,
      child: Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: EdgeInsets.all(tokens.dialogInsetPadding),
        shape: shape,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: effectiveWidth,
            maxHeight: availableHeight.clamp(160, double.infinity).toDouble(),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: tokens.popupHeaderMinHeight,
                ),
                child: Padding(
                  padding: tokens.cardPadding.add(
                    EdgeInsets.only(top: headerTopInset),
                  ),
                  child: Row(
                    children: [
                      Icon(icon, size: 24, color: tokens.primaryColor),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          title,
                          style: tokens.captionStyle.copyWith(
                            color: Colors.black,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (headerDividerGap > 0) SizedBox(height: headerDividerGap),
              Divider(height: 1, color: tokens.borderColor),
              Flexible(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: tokens.cardPadding,
                  child: content,
                ),
              ),
              Divider(height: 1, color: tokens.borderColor),
              SizedBox(
                key: const ValueKey('laoo-action-dialog-footer'),
                width: double.infinity,
                child: Padding(
                  padding: tokens.cardPadding,
                  child: leadingActions.isEmpty
                      ? Align(
                          alignment: Alignment.centerRight,
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            runSpacing: 8,
                            children: actions,
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final leading = Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: leadingActions,
                            );
                            if (constraints.maxWidth < 460) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: leading,
                                  ),
                                  const SizedBox(height: 8),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: actions,
                                    ),
                                  ),
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: leading,
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (
                                      var i = 0;
                                      i < actions.length;
                                      i++
                                    ) ...[
                                      if (i > 0) const SizedBox(width: 8),
                                      actions[i],
                                    ],
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LaooPaginationCard extends StatelessWidget {
  const LaooPaginationCard({
    required this.tokens,
    required this.page,
    required this.pageCount,
    required this.pageSize,
    required this.total,
    required this.onPrevious,
    required this.onNext,
    this.borderless = false,
    super.key,
  });

  final LaooWorkspaceUiTokens tokens;
  final int page;
  final int pageCount;
  final int pageSize;
  final int total;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final bool borderless;

  @override
  Widget build(BuildContext context) {
    final start = total == 0 ? 0 : ((page - 1) * pageSize) + 1;
    final end = total == 0 ? 0 : (page * pageSize).clamp(0, total);
    return SizedBox(
      height: tokens.paginationHeight,
      child: LaooSurfaceCard(
        tokens: tokens,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            alignment: WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: tokens.itemSpacing,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton(
                    onPressed: onPrevious,
                    style: _buttonStyle(tokens),
                    child: const Icon(Icons.chevron_left, size: 22),
                  ),
                  const SizedBox(width: 6),
                  IgnorePointer(
                    child: FilledButton(
                      onPressed: () {},
                      style: _buttonStyle(tokens),
                      child: Text('$page'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: onNext,
                    style: _buttonStyle(tokens),
                    child: const Icon(Icons.chevron_right, size: 22),
                  ),
                ],
              ),
              Text('$start-$end จาก $total', style: tokens.tableStyle),
            ],
          ),
        ),
      ),
    );
  }

  ButtonStyle _buttonStyle(
    LaooWorkspaceUiTokens tokens,
  ) => FilledButton.styleFrom(
    minimumSize: Size(tokens.paginationButtonSize, tokens.paginationButtonSize),
    maximumSize: Size(tokens.paginationButtonSize, tokens.paginationButtonSize),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: EdgeInsets.zero,
    textStyle: tokens.buttonStyle,
    foregroundColor: Colors.white,
    backgroundColor: tokens.primaryColor,
    disabledBackgroundColor: Colors.grey.shade300,
    disabledForegroundColor: Colors.grey.shade700,
    side: borderless ? BorderSide.none : BorderSide(color: tokens.primaryColor),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.radius),
    ),
  );
}

class LaooListWorkspace extends StatelessWidget {
  const LaooListWorkspace({
    required this.tokens,
    required this.caption,
    required this.filter,
    required this.table,
    required this.pagination,
    super.key,
  });

  final LaooWorkspaceUiTokens tokens;
  final Widget caption;
  final Widget filter;
  final Widget table;
  final Widget pagination;

  @override
  Widget build(BuildContext context) => Padding(
    padding: tokens.contentMargin,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        caption,
        SizedBox(height: tokens.captionFilterSpacing),
        LaooFilterCard(tokens: tokens, child: filter),
        SizedBox(height: tokens.sectionSpacing),
        Expanded(
          child: LaooTableCard(tokens: tokens, child: table),
        ),
        SizedBox(height: tokens.sectionSpacing),
        pagination,
      ],
    ),
  );
}
