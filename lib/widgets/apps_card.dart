import 'package:flutter/material.dart';

import 'remote_button.dart';
import 'remote_card.dart';

/// Streaming shortcuts. The key of each entry is looked up in the brand's
/// `keys:` map, so a config without that app simply reports it as unsupported.
const _apps = <({String label, IconData icon, Color color, String key})>[
  (
    label: 'Netflix',
    icon: Icons.play_circle_fill,
    color: Color(0xFFE50914),
    key: 'netflix',
  ),
  (
    label: 'Disney+',
    icon: Icons.movie,
    color: Color(0xFF113CCF),
    key: 'disney_plus',
  ),
  (
    label: 'Prime',
    icon: Icons.shopping_bag,
    color: Color(0xFF00A8E1),
    key: 'amazon_prime',
  ),
  (
    label: 'YouTube',
    icon: Icons.play_arrow,
    color: Color(0xFFFF0000),
    key: 'youtube',
  ),
  (
    label: 'Spotify',
    icon: Icons.music_note,
    color: Color(0xFF1DB954),
    key: 'spotify',
  ),
  (label: 'Hulu', icon: Icons.tv, color: Color(0xFF1CE783), key: 'hulu'),
];

class AppsCard extends StatelessWidget {
  final Function(String) onOpenApp;

  const AppsCard({super.key, required this.onOpenApp});

  @override
  Widget build(BuildContext context) {
    return RemoteCard(
      title: 'Streaming Apps',
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 3,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.2,
          children: [
            for (final app in _apps)
              RemoteButton(
                icon: app.icon,
                label: app.label,
                onPressed: () => onOpenApp(app.key),
                size: 60,
                color: app.color,
              ),
          ],
        ),
      ],
    );
  }
}
