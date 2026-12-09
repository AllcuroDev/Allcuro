import 'package:flutter/material.dart';

import '../ui/remote_art.dart';

/// A category's illustration: the admin's uploaded artwork
/// (`service_categories.image_url`) when set, else the bucket file for its
/// `art` key ([asset], e.g. `categories/nursing.png`). The ALLCURO logo shows
/// while it loads.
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
    final url = imageUrl;
    return url == null || url.isEmpty
        ? RemoteArt.path(asset, width: width, height: height)
        : RemoteArt(url: url, width: width, height: height);
  }
}
