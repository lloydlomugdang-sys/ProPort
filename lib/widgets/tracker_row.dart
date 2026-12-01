// LOCATION: lib/widgets/tracker_row.dart

import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../constants/app_text_styles.dart';

enum TrackerStatus { none, complete, incomplete }

class TrackerRow extends StatelessWidget {
  const TrackerRow({
    super.key,
    required this.label,
    required this.status,
    this.onTap,
    this.reason,
    this.statusText,
    this.icon,
  });

  /// Optional leading icon shown in a tinted square.

  final String label;
  final TrackerStatus status;
  final VoidCallback? onTap;
  final String? reason;
  final String? statusText;
  final IconData? icon;

  String get _statusText => switch (status) {
    TrackerStatus.none => 'None',
    TrackerStatus.complete => 'Complete',
    TrackerStatus.incomplete => 'Incomplete',
  };

  Color get _chipBg => switch (status) {
    TrackerStatus.none => AppColors.statusNoneBg,
    TrackerStatus.complete => AppColors.statusCompleteBg,
    TrackerStatus.incomplete => AppColors.statusIncompleteBg,
  };

  Color get _chipText => switch (status) {
    TrackerStatus.none => AppColors.statusNoneText,
    TrackerStatus.complete => AppColors.statusCompleteText,
    TrackerStatus.incomplete => AppColors.statusIncompleteText,
  };

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) ...[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: AppColors.primary),
              ),
              const SizedBox(width: 12),
            ],
            // Title and status share the first line; the explanation gets the
            // full width underneath instead of a narrow column beside the pill.
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            label,
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _chipBg,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          statusText ?? _statusText,
                          style: AppTextStyles.chipText.copyWith(
                            color: _chipText,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (reason != null && reason!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        reason!,
                        style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
