import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../network/supabase_config.dart';

/// Public URL of a category / service artwork in the `service-images` Storage
/// bucket, e.g. `services/bandage.png`. The files are the ones in the repo's
/// `supabase_icons/` folder (uploaded by `upload_icons_to_supabase.py`).
/// Empty when the app was built without a Supabase URL.
String careArtUrl(String path) {
  if (path.isEmpty || SupabaseConfig.url.isEmpty) return '';
  if (path.startsWith('http')) return path;
  return '${SupabaseConfig.url}/storage/v1/object/public/service-images/$path';
}

/// The ALLCURO mark: the green rounded box with the wordmark, the same file
/// as the website's `public/logo.svg` and the partner app's logo.
class AllcuroLogo extends StatelessWidget {
  final double size;

  const AllcuroLogo({super.key, this.size = 40});

  static const asset = 'assets/brand/logo.svg';

  @override
  Widget build(BuildContext context) => SvgPicture.asset(asset, width: size, height: size);
}

/// An image from Supabase Storage. Shows the ALLCURO logo while it loads, and
/// keeps showing it if the image can't be fetched (offline, missing file).
class RemoteArt extends StatelessWidget {
  final String url;
  final double width;
  final double height;
  final BoxFit fit;

  const RemoteArt({super.key, required this.url, required this.width, required this.height, this.fit = BoxFit.contain});

  /// Artwork by its bucket path, e.g. `categories/nursing.png` (see [careArtUrl]).
  RemoteArt.path(String path, {Key? key, required double width, required double height, BoxFit fit = BoxFit.contain})
    : this(key: key, url: careArtUrl(path), width: width, height: height, fit: fit);

  @override
  Widget build(BuildContext context) {
    final shortest = width < height ? width : height;
    final placeholder = SizedBox(
      width: width,
      height: height,
      child: Center(child: AllcuroLogo(size: (shortest * 0.55).clamp(14.0, 56.0))),
    );
    if (url.isEmpty) return placeholder;
    return Image.network(
      url,
      width: width,
      height: height,
      fit: fit,
      frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : placeholder,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}
