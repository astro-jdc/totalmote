import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'remote_card.dart';

class TextInputCard extends StatelessWidget {
  final VoidCallback onShowDialog;

  const TextInputCard({super.key, required this.onShowDialog});

  @override
  Widget build(BuildContext context) {
    return RemoteCard(
      title: 'Text Input',
      children: [
        ElevatedButton.icon(
          onPressed: onShowDialog,
          icon: const Icon(Icons.keyboard),
          label: const Text('Type with Phone Keyboard'),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(double.infinity, 50),
            backgroundColor: AppColors.textInput,
          ),
        ),
      ],
    );
  }
}
