import 'package:flutter/material.dart';

enum DeviceSize { mobile, tablet, desktop }

/// Breakpoints aligned with web Tailwind layout (`md`: 600, `lg`: 1024).
class ResponsiveBreakpoints {
  static const double tabletMin = 600;
  static const double desktopMin = 1024;
  static const double splitPosMin = 840;

  static DeviceSize ofWidth(double width) {
    if (width >= desktopMin) return DeviceSize.desktop;
    if (width >= tabletMin) return DeviceSize.tablet;
    return DeviceSize.mobile;
  }

  static DeviceSize of(BuildContext context) =>
      ofWidth(MediaQuery.sizeOf(context).width);

  static bool isMobile(BuildContext context) =>
      of(context) == DeviceSize.mobile;

  static bool isTablet(BuildContext context) =>
      of(context) == DeviceSize.tablet;

  static bool isDesktop(BuildContext context) =>
      of(context) == DeviceSize.desktop;

  static bool isWidePos(double width) => width >= splitPosMin;

  /// Computes responsive column count given [width] and target [minTileWidth].
  static int gridColumns(
    double width, {
    double minTileWidth = 175,
    int minColumns = 2,
    int maxColumns = 6,
  }) {
    final count = (width / minTileWidth).floor();
    return count.clamp(minColumns, maxColumns);
  }
}

/// Builds distinct layouts for mobile, tablet, and desktop screen widths.
class ResponsiveBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, BoxConstraints constraints) mobile;
  final Widget Function(BuildContext context, BoxConstraints constraints)? tablet;
  final Widget Function(BuildContext context, BoxConstraints constraints)? desktop;

  const ResponsiveBuilder({
    super.key,
    required this.mobile,
    this.tablet,
    this.desktop,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = ResponsiveBreakpoints.ofWidth(constraints.maxWidth);
        switch (size) {
          case DeviceSize.desktop:
            return (desktop ?? tablet ?? mobile)(context, constraints);
          case DeviceSize.tablet:
            return (tablet ?? mobile)(context, constraints);
          case DeviceSize.mobile:
            return mobile(context, constraints);
        }
      },
    );
  }
}

/// Centers content with a comfortable [maxWidth] on tablets and desktops.
class ResponsiveConstrainedBox extends StatelessWidget {
  final double maxWidth;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const ResponsiveConstrainedBox({
    super.key,
    this.maxWidth = 760,
    required this.child,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    Widget content = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    );
    if (padding != null) {
      content = Padding(padding: padding!, child: content);
    }
    return Align(
      alignment: Alignment.topCenter,
      child: content,
    );
  }
}

/// Renders a single-column [ListView] on phones and a multi-column masonry layout
/// on wider viewports so cards with varying content height never clip or overflow.
class ResponsiveMasonryList<T> extends StatelessWidget {
  final List<T> items;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final EdgeInsetsGeometry padding;
  final double minTileWidth;
  final double columnSpacing;
  final int maxColumns;

  const ResponsiveMasonryList({
    super.key,
    required this.items,
    required this.itemBuilder,
    this.padding = const EdgeInsets.all(16),
    this.minTileWidth = 360,
    this.columnSpacing = 12,
    this.maxColumns = 3,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final cols = ResponsiveBreakpoints.gridColumns(
          constraints.maxWidth,
          minTileWidth: minTileWidth,
          minColumns: 1,
          maxColumns: maxColumns,
        );
        if (cols == 1) {
          return ListView.builder(
            padding: padding,
            itemCount: items.length,
            itemBuilder: (itemCtx, index) => itemBuilder(itemCtx, items[index]),
          );
        }

        final buckets = List.generate(cols, (_) => <T>[]);
        for (var i = 0; i < items.length; i++) {
          buckets[i % cols].add(items[i]);
        }

        return SingleChildScrollView(
          padding: padding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < cols; c++) ...[
                if (c > 0) SizedBox(width: columnSpacing),
                Expanded(
                  child: Column(
                    children: buckets[c]
                        .map((item) => itemBuilder(ctx, item))
                        .toList(),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
