import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Small "Required" / "Optional" chip shown beside a setup step's title.
class RequirementTag extends StatelessWidget {
  final bool required;

  const RequirementTag({super.key, required this.required});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: required ? AppColors.warningSoft : AppColors.secondary,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(
          color: required ? AppColors.warning.withValues(alpha: 0.35) : AppColors.border,
        ),
      ),
      child: Text(
        required ? 'REQUIRED' : 'OPTIONAL',
        style: TextStyle(
          fontSize: 8.5,
          height: 1.3,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
          // Deep amber: the theme's warning tone is too light for 8.5pt text.
          color: required ? const Color(0xFFB45309) : AppColors.mutedForeground,
        ),
      ),
    );
  }
}

/// A step's description line, led by its [RequirementTag] (so the title
/// above keeps its full width). The description shortens first.
class TaggedSubtitle extends StatelessWidget {
  final String text;
  final TextStyle style;
  final bool required;

  const TaggedSubtitle({super.key, required this.text, required this.style, required this.required});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          RequirementTag(required: required),
          const SizedBox(width: 6),
          Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
        ],
      ),
    );
  }
}
