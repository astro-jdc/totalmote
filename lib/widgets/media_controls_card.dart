import 'package:flutter/material.dart';

import 'remote_button.dart';
import 'remote_card.dart';

class MediaControlsCard extends StatelessWidget {
  final Function(String) onSendKey;

  const MediaControlsCard({super.key, required this.onSendKey});

  @override
  Widget build(BuildContext context) {
    return RemoteCard(
      title: 'Media Controls',
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final (label, icon, key) in const [
              ('Rewind', Icons.fast_rewind, 'rewind'),
              ('Play', Icons.play_arrow, 'play'),
              ('Pause', Icons.pause, 'pause'),
              ('Forward', Icons.fast_forward, 'fast_forward'),
            ])
              RemoteButton(
                icon: icon,
                label: label,
                onPressed: () => onSendKey(key),
              ),
          ],
        ),
        const SizedBox(height: 12),
        RemoteButton(
          icon: Icons.stop,
          label: 'Stop',
          onPressed: () => onSendKey('stop'),
        ),
      ],
    );
  }
}
