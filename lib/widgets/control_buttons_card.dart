import 'package:flutter/material.dart';

import 'remote_button.dart';
import 'remote_card.dart';

class ControlButtonsCard extends StatelessWidget {
  final Function(String) onSendKey;

  const ControlButtonsCard({super.key, required this.onSendKey});

  @override
  Widget build(BuildContext context) {
    return RemoteCard(
      children: [
        _row([
          ('Back', Icons.arrow_back, 'back'),
          ('Home', Icons.home, 'home'),
          ('Menu', Icons.menu, 'menu'),
        ]),
        const SizedBox(height: 16),
        _row([
          ('Vol-', Icons.volume_down, 'volume_down'),
          ('Mute', Icons.volume_mute, 'mute'),
          ('Vol+', Icons.volume_up, 'volume_up'),
        ]),
        const SizedBox(height: 16),
        _row([
          ('Ch+', Icons.arrow_upward, 'channel_up'),
          ('Ch-', Icons.arrow_downward, 'channel_down'),
          ('Source', Icons.input, 'source'),
        ]),
      ],
    );
  }

  Widget _row(List<(String, IconData, String)> buttons) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        for (final (label, icon, key) in buttons)
          RemoteButton(
            icon: icon,
            label: label,
            onPressed: () => onSendKey(key),
          ),
      ],
    );
  }
}
