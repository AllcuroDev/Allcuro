import 'package:flutter/material.dart';

import '../ui/care_icon.dart';

/// A category's illustration tile: the admin's uploaded artwork
/// (`service_categories.image_url`) when set, else the bundled asset — same
/// size and look as [CareIllustrationTile].
class CategoryArtTile extends StatelessWidget {
  final String asset;
  final String? imageUrl;
  final double width;
  final double height;
  final double radius;

  const CategoryArtTile({
    super.key,
    required this.asset,
    this.imageUrl,
    this.width = 64,
    this.height = 60,
    this.radius = 18,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = CareIllustrationTile(asset: asset, width: width, height: height, radius: radius);
    final url = imageUrl;
    if (url == null || url.isEmpty) return fallback;
    return SizedBox(
      width: width,
      height: height,
      child: Image.network(
        url,
        width: width,
        height: height,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
