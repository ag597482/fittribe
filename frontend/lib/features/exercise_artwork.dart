import 'package:flutter/material.dart';

import '../core/ui.dart';

/// Illustrations are bundled with each release; no signed links or uploads needed.
class ExerciseArtwork extends StatelessWidget {
  const ExerciseArtwork({
    super.key,
    required this.artworkKey,
    required this.name,
  });
  final String artworkKey, name;
  @override
  Widget build(BuildContext context) {
    if (!RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$').hasMatch(artworkKey) ||
        artworkKey.length > 80) {
      return const SizedBox.shrink();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Image.asset(
        'assets/exercises/$artworkKey.webp',
        height: 220,
        width: double.infinity,
        fit: BoxFit.contain,
        semanticLabel: '$name illustration',
        errorBuilder: (_, _, _) => const Note(
          'Illustration unavailable. Follow the written instructions below.',
        ),
      ),
    );
  }
}
