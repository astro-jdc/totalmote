import 'package:flutter/material.dart';

/// Central palette for the remote UI.
///
/// Every card, button and key surface pulls its colour from here so the dark
/// theme stays consistent — no raw hex literals scattered through the widgets.
class AppColors {
  AppColors._();

  // Surfaces
  static const Color cardBackground = Color(0xFF16213e);
  static const Color buttonSurface = Color(0xFF0f3460);
  static const Color codeBackground = Color(0xFF0f1419);

  // Accents
  static final Color scan = Colors.purple[700]!;
  static final Color keyboard = Colors.purple[700]!;
  static final Color textInput = Colors.teal[700]!;
  static final Color browser = Colors.blue[700]!;
  static final Color confirm = Colors.blue[800]!;
  static final Color danger = Colors.red[700]!;
}

/// Shared text styles for section headings inside [RemoteCard].
class AppTextStyles {
  AppTextStyles._();

  static const TextStyle sectionTitle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.bold,
  );
}
