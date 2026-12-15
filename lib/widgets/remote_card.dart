import 'package:flutter/material.dart';

import '../config/app_theme.dart';

/// The dark panel every section of the remote sits on.
///
/// Replaces the `Card(elevation: 4, color: …) > Padding > Column` block that
/// was copy-pasted into each card widget.
class RemoteCard extends StatelessWidget {
  final String? title;
  final EdgeInsetsGeometry padding;
  final CrossAxisAlignment crossAxisAlignment;
  final List<Widget> children;

  const RemoteCard({
    super.key,
    this.title,
    this.padding = const EdgeInsets.all(16),
    this.crossAxisAlignment = CrossAxisAlignment.center,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 4,
      color: AppColors.cardBackground,
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: crossAxisAlignment,
          children: [
            if (title != null) ...[
              Text(title!, style: AppTextStyles.sectionTitle),
              const SizedBox(height: 12),
            ],
            ...children,
          ],
        ),
      ),
    );
  }
}
