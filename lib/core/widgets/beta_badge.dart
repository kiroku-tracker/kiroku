import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Метка «Бета» у раздела, который ещё дорабатывается.
class BetaBadge extends StatelessWidget {
  const BetaBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Ещё дорабатывается, возможны ошибки',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.accent.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Text(
          'Бета',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.accentText,
          ),
        ),
      ),
    );
  }
}
