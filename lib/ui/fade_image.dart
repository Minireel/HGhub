import 'package:flutter/material.dart';

/// Network cover image with smooth fade-in on first load while rendering
/// synchronously cached frames immediately without flicker.
class HGCoverImage extends StatelessWidget {
  const HGCoverImage({
    super.key,
    required this.url,
    required this.placeholder,
    this.cacheWidth = 400,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  final String url;
  final Widget placeholder;
  final int? cacheWidth;
  final BoxFit fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Image.network(
      url,
      fit: fit,
      alignment: alignment,
      cacheWidth: cacheWidth,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || reduce) {
          return frame == null ? placeholder : child;
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            placeholder,
            AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              child: child,
            ),
          ],
        );
      },
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}
