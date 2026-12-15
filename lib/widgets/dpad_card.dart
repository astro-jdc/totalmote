import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'remote_button.dart';
import 'remote_card.dart';

class DPadCard extends StatelessWidget {
  final Function(String) onSendKey;

  const DPadCard({super.key, required this.onSendKey});

  @override
  Widget build(BuildContext context) {
    return RemoteCard(
      padding: const EdgeInsets.all(24),
      children: [
        RemoteButton(
          icon: Icons.keyboard_arrow_up,
          onPressed: () => onSendKey('up'),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RemoteButton(
              icon: Icons.keyboard_arrow_left,
              onPressed: () => onSendKey('left'),
            ),
            const SizedBox(width: 12),
            RemoteButton(
              icon: Icons.circle,
              label: 'OK',
              size: 80,
              onPressed: () => onSendKey('enter'),
              color: AppColors.confirm,
            ),
            const SizedBox(width: 12),
            RemoteButton(
              icon: Icons.keyboard_arrow_right,
              onPressed: () => onSendKey('right'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        RemoteButton(
          icon: Icons.keyboard_arrow_down,
          onPressed: () => onSendKey('down'),
        ),
      ],
    );
  }
}
