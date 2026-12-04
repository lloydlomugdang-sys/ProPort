import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';
import '../widgets/motion.dart';
import 'tab_reselect.dart';

/// Page with a navy header that collapses on scroll, like the Dashboard.
///
/// The large title (or [expanded] content) fades and slides away as the page
/// scrolls, a compact title fades in at the top, and [pinned] (for example a
/// search field) stays at the bottom of the header. Pulling down stretches
/// the header. Used by the main tabs: Files, Profile and Settings.
class NavyHeaderPage extends StatefulWidget {
  const NavyHeaderPage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.expanded,
    this.expandedHeight,
    this.pinned,
    this.pinnedHeight = 46,
    this.collapsePinned = false,
    this.child,
    this.fullBody,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 110),
    this.onRefresh,
    this.tabIndex,
  });

  /// Page title. Shown large at rest, and in the compact bar when collapsed.
  final String title;
  final String? subtitle;

  /// Icon buttons at the top right, styled for the navy background.
  final List<Widget> actions;

  /// Custom content in place of the large title and subtitle.
  final Widget? expanded;

  /// Height of [expanded] at a text scale of 1.
  final double? expandedHeight;

  /// Widget that stays in the header when it collapses, such as search.
  final Widget? pinned;
  final double pinnedHeight;

  /// When true, [pinned] scrolls away with the large title instead of
  /// staying in the compact bar.
  final bool collapsePinned;

  /// Scrolling page content.
  final Widget? child;

  /// Replaces the scrolling content, for loading and error states.
  final Widget? fullBody;

  /// Padding around [child]. The header height is added to the top.
  final EdgeInsets padding;
  final Future<void> Function()? onRefresh;

  /// The main tab this page is, if any. Tapping that tab again scrolls the
  /// page back to the top.
  final int? tabIndex;

  @override
  State<NavyHeaderPage> createState() => _NavyHeaderPageState();
}

class _NavyHeaderPageState extends State<NavyHeaderPage> {
  static const double _toolbar = 52;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    TabReselect.signal.addListener(_onTabReselected);
  }

  void _onTabReselected() {
    final tab = widget.tabIndex;
    if (tab != null && TabReselect.signal.value.$1 == tab && mounted) {
      TabReselect.scrollToTop(context, _scroll);
    }
  }

  @override
  void dispose() {
    TabReselect.signal.removeListener(_onTabReselected);
    _scroll.dispose();
    super.dispose();
  }

  double get _offset => _scroll.hasClients ? _scroll.offset : 0;

  double _largeHeight(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final base =
        widget.expandedHeight ?? (widget.subtitle == null ? 46.0 : 68.0);
    return base * scale.clamp(1.0, 1.6) + 14;
  }

  double _pinnedHeight(BuildContext context) =>
      widget.pinned == null ? 0 : widget.pinnedHeight + 16;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final large = _largeHeight(context);
    final pinned = _pinnedHeight(context);
    final maxHeight = top + _toolbar + large + pinned + 8;

    Widget body;
    if (widget.fullBody != null) {
      body = Padding(
        padding: EdgeInsets.only(top: maxHeight),
        child: widget.fullBody,
      );
    } else {
      body = SingleChildScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: widget.padding.copyWith(top: maxHeight + widget.padding.top),
        // Keeps scrolling a cheap layer move: the cards are not repainted
        // every frame while the header animates.
        child: RepaintBoundary(child: widget.child),
      );
      if (widget.onRefresh != null) {
        body = RefreshIndicator(
          color: AppColors.primary,
          edgeOffset: maxHeight,
          onRefresh: widget.onRefresh!,
          child: body,
        );
      }
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Stack(
          children: [
            Positioned.fill(child: body),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _scroll,
                  builder: (context, _) =>
                      _buildHeader(context, top, large, pinned, maxHeight),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    double top,
    double large,
    double pinned,
    double maxHeight,
  ) {
    final offset = _offset;
    final range = widget.collapsePinned ? large + pinned : large;
    final collapse = offset.clamp(0.0, range);
    final pull = (-offset).clamp(0.0, 240.0);
    final t = range == 0 ? 1.0 : collapse / range;
    final pinnedOpacity = widget.collapsePinned
        ? (1 - collapse / (range * 0.75)).clamp(0.0, 1.0)
        : 1.0;
    final largeOpacity = (1 - collapse / (large * 0.6)).clamp(0.0, 1.0);
    final compactOpacity = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
    final radius = 24 * (1 - t);

    return Container(
      height: maxHeight - collapse + pull,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: AppColors.heroGradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(radius)),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryDark.withValues(alpha: 0.22 * t),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: top + pull * 0.5 + _toolbar - collapse * 0.5,
            left: 20,
            right: 20,
            height: large,
            child: Offstage(
              offstage: largeOpacity == 0,
              child: Opacity(
                opacity: largeOpacity,
                child: Transform.scale(
                  scale: 1 + pull / 900,
                  alignment: widget.expanded == null
                      ? Alignment.topLeft
                      : Alignment.topCenter,
                  child: widget.expanded ?? _buildLargeTitle(),
                ),
              ),
            ),
          ),
          Positioned(
            top: top,
            left: 0,
            right: 0,
            height: _toolbar,
            child: Row(
              children: [
                const SizedBox(width: 20),
                Expanded(
                  child: Offstage(
                    offstage: compactOpacity == 0,
                    child: Opacity(
                      opacity: compactOpacity,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _scroll.animateTo(
                          0,
                          duration: const Duration(milliseconds: 450),
                          curve: Motion.enter,
                        ),
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ...widget.actions,
                const SizedBox(width: 8),
              ],
            ),
          ),
          if (widget.pinned != null)
            Positioned(
              left: 20,
              right: 20,
              bottom: 16 + 8,
              height: widget.pinnedHeight,
              child: IgnorePointer(
                ignoring: pinnedOpacity < 0.5,
                child: Opacity(opacity: pinnedOpacity, child: widget.pinned!),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLargeTitle() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.poppins(
            fontSize: 28,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            height: 1.2,
          ),
        ),
        if (widget.subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            widget.subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              fontSize: 13,
              color: AppColors.onHeroMuted,
            ),
          ),
        ],
      ],
    );
  }
}

/// Round icon button for the navy header.
class NavyHeaderAction extends StatelessWidget {
  const NavyHeaderAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 22),
      color: Colors.white,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.12),
      ),
    );
  }
}
