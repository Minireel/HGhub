import 'package:flutter/material.dart';

/// Animate the placeholder group together without rebuilding its layout.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, required this.child});
  final Widget child;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    lowerBound: .56,
    upperBound: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      pulse.value = 1;
    } else if (!pulse.isAnimating) {
      pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: '加载中',
    excludeSemantics: true,
    child: IgnorePointer(
      child: FadeTransition(opacity: pulse, child: widget.child),
    ),
  );
}

class Bone extends StatelessWidget {
  const Bone({super.key, this.width, this.height, this.radius = 6, this.color});
  final double? width, height;
  final double radius;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color:
            color ??
            Theme.of(context).colorScheme.onSurface.withValues(alpha: .115),
      ),
    ),
  );
}

class PosterSkeleton extends StatelessWidget {
  const PosterSkeleton({super.key, this.subtitle = false});
  final bool subtitle;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Expanded(child: Bone(radius: 10)),
      const SizedBox(height: 10),
      const FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: .8,
        child: Bone(height: 12),
      ),
      if (subtitle) ...[
        const SizedBox(height: 8),
        const FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: .45,
          child: Bone(height: 10),
        ),
      ],
      const SizedBox(height: 6),
    ],
  );
}

class SkeletonRows extends StatelessWidget {
  const SkeletonRows({
    super.key,
    this.count = 6,
    this.avatar = false,
    this.cover = true,
    this.large = false,
  });
  final int count;
  final bool avatar, cover, large;
  @override
  Widget build(BuildContext context) => Skeleton(
    child: Column(
      children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                if (cover) ...[
                  Bone(
                    width: large ? 58 : 40,
                    height: large
                        ? 78
                        : avatar
                        ? 40
                        : 54,
                    radius: avatar ? 20 : 7,
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FractionallySizedBox(
                        widthFactor: i.isEven ? .58 : .72,
                        child: const Bone(height: 14),
                      ),
                      const SizedBox(height: 10),
                      const FractionallySizedBox(
                        widthFactor: .36,
                        child: Bone(height: 10),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key});
  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xff101113),
    child: Skeleton(
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 96),
          child: Align(
            alignment: Alignment.bottomLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Bone(width: 94, height: 14, color: Colors.white24),
                SizedBox(height: 14),
                Bone(width: 260, height: 24, color: Colors.white30),
                SizedBox(height: 12),
                Bone(width: 178, height: 14, color: Colors.white24),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
