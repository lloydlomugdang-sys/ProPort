// LOCATION: lib/widgets/bottom_nav_bar.dart

import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_colors.dart';
import '../widgets/motion.dart';

/// Floating bottom navigation: Home | Files | + | Profile | Settings.
class GradBottomNavBar extends StatelessWidget {
  const GradBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTabChanged,
    required this.onAddTapped,
    this.isAddExpanded = false,
  });

  /// 0=Home  1=Files  2=Profile  3=Settings
  final int currentIndex;
  final ValueChanged<int> onTabChanged;
  final VoidCallback onAddTapped;
  final bool isAddExpanded;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    // A floating pill on the page background, with the + raised in the
    // middle as the main action.
    return Container(
      color: AppColors.background,
      padding: EdgeInsets.fromLTRB(16, 4, 16, (bottom > 0 ? bottom : 8) + 6),
      child: Container(
        height: 68,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(34),
          border: Border.all(
            color: AppColors.cardBorder.withValues(alpha: 0.7),
            width: 0.8,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.primaryDark.withValues(
                alpha: AppColors.isDark ? 0.40 : 0.12,
              ),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: AppColors.primaryDark.withValues(alpha: 0.05),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            // Five equal slots (the + is the middle one) inside 6px edges.
            final slot = (box.maxWidth - 12) / 5;
            final slotIndex = currentIndex < 2
                ? currentIndex
                : currentIndex + 1;
            return Stack(
              children: [
                // A soft pill behind the active tab. Switching tabs
                // stretches it toward the new tab, then the back edge
                // catches up, like a drop of liquid.
                _LiquidPill(
                  slot: slotIndex,
                  slotWidth: slot,
                  reduced: Motion.reduced(context),
                ),
                Positioned.fill(
                  child: Row(
                    children: [
                      const SizedBox(width: 6),
                      _NavItem(
                        icon: Icons.home_outlined,
                        activeIcon: Icons.home_rounded,
                        label: 'Home',
                        isActive: currentIndex == 0,
                        onTap: () => onTabChanged(0),
                      ),
                      _NavItem(
                        icon: Icons.folder_outlined,
                        activeIcon: Icons.folder_rounded,
                        label: 'Files',
                        isActive: currentIndex == 1,
                        onTap: () => onTabChanged(1),
                      ),
                      _AddButton(isExpanded: isAddExpanded, onTap: onAddTapped),
                      _NavItem(
                        icon: Icons.person_outline,
                        activeIcon: Icons.person_rounded,
                        label: 'Profile',
                        isActive: currentIndex == 2,
                        onTap: () => onTabChanged(2),
                      ),
                      _NavItem(
                        icon: Icons.settings_outlined,
                        activeIcon: Icons.settings_rounded,
                        label: 'Settings',
                        isActive: currentIndex == 3,
                        onTap: () => onTabChanged(3),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The round + in the middle of the bar. Turns into an × while the add
/// menu is open.
class _AddButton extends StatelessWidget {
  const _AddButton({required this.isExpanded, required this.onTap});

  final bool isExpanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Center(
        child: Semantics(
          button: true,
          label: isExpanded ? 'Close add menu' : 'Add',
          excludeSemantics: true,
          child: PressableScale(
            scale: 0.94,
            child: GestureDetector(
              onTap: onTap,
              behavior: HitTestBehavior.opaque,
              child: Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: AppColors.primaryFill,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primaryFill.withValues(alpha: 0.28),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: AnimatedRotation(
                  turns: isExpanded ? 0.125 : 0,
                  duration: Motion.fast,
                  curve: Motion.enter,
                  child: const Icon(
                    Icons.add_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = isActive ? AppColors.primary : AppColors.textMuted;
    return Expanded(
      child: Semantics(
        selected: isActive,
        child: PressableScale(
          scale: 0.94,
          child: GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // The active icon lifts a little.
                AnimatedSlide(
                  offset: Offset(0, isActive ? -2 / 24 : 0),
                  duration: Motion.fast,
                  curve: Motion.enter,
                  child: AnimatedSwitcher(
                    duration: Motion.fast,
                    switchInCurve: Motion.enter,
                    switchOutCurve: Curves.easeOut,
                    child: Icon(
                      isActive ? activeIcon : icon,
                      key: ValueKey(isActive),
                      color: color,
                      size: 24,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedDefaultTextStyle(
                  duration: Motion.fast,
                  curve: Motion.enter,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                    color: isActive
                        ? AppColors.textPrimary
                        : AppColors.textMuted,
                  ),
                  child: Text(label, maxLines: 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidPill extends StatefulWidget {
  const _LiquidPill({
    required this.slot,
    required this.slotWidth,
    required this.reduced,
  });

  final int slot;
  final double slotWidth;
  final bool reduced;

  @override
  State<_LiquidPill> createState() => _LiquidPillState();
}

class _LiquidPillState extends State<_LiquidPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: Motion.medium,
    value: 1,
  );
  late int _from = widget.slot;

  // The edge on the side of the move goes first; the other edge follows.
  late final Animation<double> _lead = CurvedAnimation(
    parent: _ctrl,
    curve: const Interval(0, 0.7, curve: Motion.enter),
  );
  late final Animation<double> _trail = CurvedAnimation(
    parent: _ctrl,
    curve: const Interval(0.25, 1, curve: Motion.enter),
  );

  @override
  void didUpdateWidget(_LiquidPill old) {
    super.didUpdateWidget(old);
    if (old.slot != widget.slot) {
      // Stretch from the old tab to the new one.
      _from = old.slot;
      if (widget.reduced) {
        _ctrl.value = 1;
      } else {
        _ctrl.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final w = widget.slotWidth;
        double left(int slot) => 6 + w * slot + 5;
        double right(int slot) => left(slot) + w - 10;
        final movingRight = widget.slot > _from;
        final l = lerpDouble(
          left(_from),
          left(widget.slot),
          movingRight ? _trail.value : _lead.value,
        )!;
        final r = lerpDouble(
          right(_from),
          right(widget.slot),
          movingRight ? _lead.value : _trail.value,
        )!;
        return Positioned(
          left: l,
          width: r - l,
          top: 7,
          bottom: 7,
          child: child!,
        );
      },
      child: DecoratedBox(
        key: const Key('nav-active-pill'),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(27),
        ),
      ),
    );
  }
}
