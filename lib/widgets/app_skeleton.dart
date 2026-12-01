import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Single-parent shimmer coordinator that sweeps a gradient across child skeleton widgets.
/// Uses a single [AnimationController] per skeleton subtree to minimize CPU/GPU load.
/// Automatically respects [MediaQuery.disableAnimationsOf] for accessibility.
class AppShimmer extends StatefulWidget {
  const AppShimmer({
    super.key,
    required this.child,
    Color? baseColor,
    Color? highlightColor,
    this.duration = const Duration(milliseconds: 1400),
  }) : _baseColor = baseColor,
       _highlightColor = highlightColor;

  final Widget child;

  final Color? _baseColor;
  final Color? _highlightColor;
  Color get baseColor => _baseColor ?? AppColors.skeletonBase;
  Color get highlightColor => _highlightColor ?? AppColors.skeletonHighlight;
  final Duration duration;

  @override
  State<AppShimmer> createState() => _AppShimmerState();
}

class _AppShimmerState extends State<AppShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      return _ShimmerColorScope(
        color: widget.baseColor,
        child: widget.child,
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) {
            final double value = _controller.value;
            // Sweep gradient from -1.0 to 2.0 to give smooth entry and exit
            final double start = (value * 3.0) - 1.0;
            return LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                widget.baseColor,
                widget.highlightColor,
                widget.baseColor,
              ],
              stops: const [0.0, 0.5, 1.0],
              transform: _SlidingGradientTransform(slidePercent: start),
            ).createShader(bounds);
          },
          child: child,
        );
      },
      child: _ShimmerColorScope(
        color: widget.baseColor,
        child: widget.child,
      ),
    );
  }
}

class _SlidingGradientTransform extends GradientTransform {
  const _SlidingGradientTransform({required this.slidePercent});

  final double slidePercent;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    return Matrix4.translationValues(bounds.width * slidePercent, 0.0, 0.0);
  }
}

class _ShimmerColorScope extends InheritedWidget {
  const _ShimmerColorScope({
    required this.color,
    required super.child,
  });

  final Color color;

  static Color of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_ShimmerColorScope>();
    return scope?.color ?? AppColors.skeletonBase;
  }

  @override
  bool updateShouldNotify(_ShimmerColorScope oldWidget) => color != oldWidget.color;
}

// ─── Base Primitives ─────────────────────────────────────────────────────────

/// A rounded rectangle placeholder box that adopts the ambient [AppShimmer] gradient.
class AppSkeletonBox extends StatelessWidget {
  const AppSkeletonBox({
    super.key,
    this.width,
    this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.margin,
  });

  final double? width;
  final double? height;
  final BorderRadiusGeometry borderRadius;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final color = _ShimmerColorScope.of(context);
    return Container(
      width: width,
      height: height,
      margin: margin,
      decoration: BoxDecoration(
        color: color,
        borderRadius: borderRadius,
      ),
    );
  }
}

/// A text line placeholder with natural height and rounded ends.
class AppSkeletonText extends StatelessWidget {
  const AppSkeletonText({
    super.key,
    this.width,
    this.height = 14,
    this.borderRadius = const BorderRadius.all(Radius.circular(4)),
    this.margin,
  });

  final double? width;
  final double height;
  final BorderRadiusGeometry borderRadius;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    return AppSkeletonBox(
      width: width,
      height: height,
      borderRadius: borderRadius,
      margin: margin,
    );
  }
}

/// A container card mirroring GradPort's card container style.
class AppSkeletonCard extends StatelessWidget {
  const AppSkeletonCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: borderRadius,
        border: Border.all(color: AppColors.cardBorder, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

// ─── Compound Skeletons ───────────────────────────────────────────────────────

/// Skeleton row mimicking [FolderRowItem].
class FolderRowSkeleton extends StatelessWidget {
  const FolderRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: const [
          AppSkeletonBox(
            width: 38,
            height: 38,
            borderRadius: BorderRadius.all(Radius.circular(10)),
          ),
          SizedBox(width: 14),
          Expanded(
            child: AppSkeletonText(
              width: 120,
              height: 15,
            ),
          ),
          SizedBox(width: 12),
          AppSkeletonBox(
            width: 28,
            height: 20,
            borderRadius: BorderRadius.all(Radius.circular(10)),
          ),
          SizedBox(width: 8),
          AppSkeletonBox(
            width: 14,
            height: 14,
            borderRadius: BorderRadius.all(Radius.circular(4)),
          ),
        ],
      ),
    );
  }
}

/// Skeleton category section with header and grouped folder rows inside a card.
class CategoryGroupSkeleton extends StatelessWidget {
  const CategoryGroupSkeleton({
    super.key,
    this.rowCount = 2,
  });

  final int rowCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: AppShimmer(
              child: AppSkeletonText(
                width: 140,
                height: 16,
                borderRadius: BorderRadius.all(Radius.circular(4)),
              ),
            ),
          ),
          _ShimmerCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: List.generate(rowCount, (index) {
                final isLast = index == rowCount - 1;
                return Column(
                  children: [
                    const FolderRowSkeleton(),
                    if (!isLast)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: 16,
                        endIndent: 16,
                        color: AppColors.divider,
                      ),
                  ],
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-page skeleton for [FilesScreen].
class FilesScreenSkeleton extends StatelessWidget {
  const FilesScreenSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        100 + MediaQuery.paddingOf(context).bottom,
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CategoryGroupSkeleton(rowCount: 3),
          CategoryGroupSkeleton(rowCount: 2),
          CategoryGroupSkeleton(rowCount: 2),
        ],
      ),
    );
  }
}

/// Multi-line paragraph skeleton for the OCR extracted text area.
class OcrTextSkeleton extends StatelessWidget {
  const OcrTextSkeleton({
    super.key,
    this.lineCount = 6,
  });

  final int lineCount;

  static const _widths = [1.0, 0.92, 0.85, 0.96, 0.70, 0.90, 0.82, 0.65];

  @override
  Widget build(BuildContext context) {
    return AppShimmer(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < lineCount; i++) ...[
              FractionallySizedBox(
                widthFactor: _widths[i % _widths.length],
                child: const AppSkeletonText(height: 13),
              ),
              if (i < lineCount - 1) const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}

/// Skeleton for a document preview card thumbnail.
class DocumentPreviewSkeleton extends StatelessWidget {
  const DocumentPreviewSkeleton({
    super.key,
    this.height = 180,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
  });

  final double height;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    return AppShimmer(
      child: AppSkeletonBox(
        height: height,
        borderRadius: borderRadius,
      ),
    );
  }
}

/// Skeleton for the [PortfolioPreviewScreen] sheet.
class PortfolioPreviewSkeleton extends StatelessWidget {
  const PortfolioPreviewSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return AppShimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header lines
            const Center(child: AppSkeletonText(width: 220, height: 18)),
            const SizedBox(height: 8),
            const Center(child: AppSkeletonText(width: 180, height: 12)),
            const SizedBox(height: 14),
            const Center(child: AppSkeletonText(width: 140, height: 16)),
            const SizedBox(height: 24),
            Divider(height: 1, color: AppColors.divider),
            const SizedBox(height: 20),

            // Student info lines
            const AppSkeletonText(width: 150, height: 15),
            const SizedBox(height: 12),
            for (var i = 0; i < 4; i++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: const [
                    AppSkeletonText(width: 100, height: 12),
                    AppSkeletonText(width: 140, height: 12),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),

            // Sections Included table
            const AppSkeletonText(width: 140, height: 15),
            const SizedBox(height: 12),
            AppSkeletonCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: const [
                          AppSkeletonText(width: 120, height: 13),
                          AppSkeletonBox(
                            width: 24,
                            height: 18,
                            borderRadius: BorderRadius.all(Radius.circular(6)),
                          ),
                        ],
                      ),
                    ),
                    if (i < 2) Divider(height: 1, color: AppColors.divider),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Document detail card
            const AppSkeletonText(width: 140, height: 15),
            const SizedBox(height: 12),
            AppSkeletonCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  AppSkeletonBox(
                    height: 140,
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                  ),
                  SizedBox(height: 10),
                  AppSkeletonText(width: 160, height: 14),
                  SizedBox(height: 6),
                  AppSkeletonText(width: 100, height: 11),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Page skeletons (round 2) ────────────────────────────────────────────────
//
// The shimmer sweeps only the grey placeholders inside each white card. A
// shimmer around the whole card would also tint the card itself and hide the
// shapes, so every card gets its own [AppShimmer].

/// White card whose placeholders shimmer.
class _ShimmerCard extends StatelessWidget {
  const _ShimmerCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) =>
      AppSkeletonCard(padding: padding, child: AppShimmer(child: child));
}

/// A section heading placeholder outside any card.
class _ShimmerHeading extends StatelessWidget {
  const _ShimmerHeading({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) =>
      AppShimmer(child: AppSkeletonText(width: width, height: 16));
}

/// One row inside a skeleton card: icon well, two text lines, optional pill.
class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({this.lineWidth = 140, this.pill = false});

  final double lineWidth;
  final bool pill;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          const AppSkeletonBox(
            width: 36,
            height: 36,
            borderRadius: BorderRadius.all(Radius.circular(10)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSkeletonText(width: lineWidth, height: 13),
                const SizedBox(height: 7),
                AppSkeletonText(width: lineWidth * 0.6, height: 10),
              ],
            ),
          ),
          if (pill)
            const AppSkeletonBox(
              width: 64,
              height: 20,
              borderRadius: BorderRadius.all(Radius.circular(10)),
            ),
        ],
      ),
    );
  }
}

/// Dashboard "Your Files" and "Portfolio Tracker" while documents load.
class DashboardFilesSkeleton extends StatelessWidget {
  const DashboardFilesSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget tile() => const Expanded(
      child: _ShimmerCard(
        padding: EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                AppSkeletonBox(
                  width: 32,
                  height: 32,
                  borderRadius: BorderRadius.all(Radius.circular(9)),
                ),
                AppSkeletonText(width: 18, height: 18),
              ],
            ),
            SizedBox(height: 14),
            AppSkeletonText(width: 96, height: 12),
          ],
        ),
      ),
    );

    return Semantics(
      label: 'Loading your documents',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _ShimmerHeading(width: 90),
          const SizedBox(height: 12),
          const _ShimmerCard(
            child: Row(
              children: [
                AppSkeletonBox(
                  width: 48,
                  height: 48,
                  borderRadius: BorderRadius.all(Radius.circular(12)),
                ),
                SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSkeletonText(width: 70, height: 11),
                    SizedBox(height: 8),
                    AppSkeletonText(width: 28, height: 20),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [tile(), const SizedBox(width: 10), tile()]),
          const SizedBox(height: 10),
          Row(children: [tile(), const SizedBox(width: 10), tile()]),
          const SizedBox(height: 24),
          const _ShimmerHeading(width: 130),
          const SizedBox(height: 12),
          const _ShimmerCard(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: [
                _SkeletonRow(lineWidth: 130, pill: true),
                _SkeletonRow(lineWidth: 150, pill: true),
                _SkeletonRow(lineWidth: 110, pill: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// File rows in a folder while the list loads.
class FileListSkeleton extends StatelessWidget {
  const FileListSkeleton({super.key, this.count = 4});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading files',
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const _ShimmerCard(
          padding: EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppSkeletonBox(
                width: 44,
                height: 54,
                borderRadius: BorderRadius.all(Radius.circular(8)),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSkeletonText(width: 170, height: 13),
                    SizedBox(height: 8),
                    AppSkeletonText(width: 90, height: 10),
                    SizedBox(height: 8),
                    AppSkeletonText(width: 150, height: 10),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Portfolio cards on My Portfolios while the list loads.
class PortfolioListSkeleton extends StatelessWidget {
  const PortfolioListSkeleton({super.key, this.count = 2});

  final int count;

  @override
  Widget build(BuildContext context) {
    const chip = AppSkeletonBox(
      width: 66,
      height: 20,
      borderRadius: BorderRadius.all(Radius.circular(10)),
    );
    return Semantics(
      label: 'Loading portfolios',
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(height: 14),
        itemBuilder: (_, _) => const _ShimmerCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSkeletonBox(
                    width: 40,
                    height: 40,
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppSkeletonText(width: 180, height: 15),
                        SizedBox(height: 8),
                        AppSkeletonText(width: 120, height: 11),
                        SizedBox(height: 6),
                        AppSkeletonText(width: 140, height: 11),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: 14),
              Row(children: [chip, SizedBox(width: 8), chip]),
              SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  AppSkeletonText(width: 110, height: 11),
                  AppSkeletonBox(
                    width: 84,
                    height: 34,
                    borderRadius: BorderRadius.all(Radius.circular(17)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Profile detail groups while the profile loads.
class ProfileDetailsSkeleton extends StatelessWidget {
  const ProfileDetailsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading profile',
      child: const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ShimmerHeading(width: 80),
            SizedBox(height: 10),
            _ShimmerCard(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(
                children: [
                  _SkeletonRow(lineWidth: 170),
                  _SkeletonRow(lineWidth: 90),
                  _SkeletonRow(lineWidth: 140),
                ],
              ),
            ),
            SizedBox(height: 20),
            _ShimmerHeading(width: 70),
            SizedBox(height: 10),
            _ShimmerCard(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: _SkeletonRow(lineWidth: 180),
            ),
          ],
        ),
      ),
    );
  }
}
