/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';

/// A soft light sweeping over loading placeholders. One per screen area;
/// the [OndeaSkeletonBox]es under it share its sweep.
class OndeaShimmer extends StatefulWidget {
  const OndeaShimmer({super.key, required this.child});

  final Widget child;

  @override
  State<OndeaShimmer> createState() => _OndeaShimmerState();
}

class _OndeaShimmerState extends State<OndeaShimmer>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.black.withValues(alpha: 0.06);
    final shine = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.02);
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = _controller.value * 2 - 0.5;
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            colors: [base, shine, base],
            stops: [
              (t - 0.25).clamp(0.0, 1.0),
              t.clamp(0.0, 1.0),
              (t + 0.25).clamp(0.0, 1.0),
            ],
          ).createShader(bounds),
          child: child,
        );
      },
    );
  }
}

/// A rounded placeholder block, painted by the [OndeaShimmer] above it.
class OndeaSkeletonBox extends StatelessWidget {
  const OndeaSkeletonBox({
    super.key,
    this.width,
    this.height,
    this.radius = 10,
  });

  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// A loading shelf: square covers with two text lines under them.
class OndeaSkeletonShelf extends StatelessWidget {
  const OndeaSkeletonShelf({
    super.key,
    required this.itemWidth,
    this.withTitle = true,
    this.count = 6,
  });

  final double itemWidth;
  final bool withTitle;
  final int count;

  @override
  Widget build(BuildContext context) {
    final margin = ongakuPageMargin(context);
    return ExcludeSemantics(
      child: OndeaShimmer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (withTitle)
              Padding(
                padding: EdgeInsets.fromLTRB(margin, 30, margin, 14),
                child: const OndeaSkeletonBox(
                  width: 180,
                  height: 22,
                  radius: 6,
                ),
              ),
            SizedBox(
              height: itemWidth + 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: margin),
                itemCount: count,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, _) => SizedBox(
                  width: itemWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      OndeaSkeletonBox(width: itemWidth, height: itemWidth),
                      const SizedBox(height: 9),
                      OndeaSkeletonBox(
                        width: itemWidth * 0.8,
                        height: 12,
                        radius: 4,
                      ),
                      const SizedBox(height: 6),
                      OndeaSkeletonBox(
                        width: itemWidth * 0.5,
                        height: 11,
                        radius: 4,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A short message with an icon and an optional button, for offline and
/// failed states.
class OndeaNotice extends StatelessWidget {
  const OndeaNotice({
    super.key,
    required this.icon,
    required this.message,
    this.title,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String? title;
  final String message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 18, margin, 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.onSurface.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colorScheme.primary.withValues(alpha: 0.14),
                ),
                child: Icon(icon, size: 20, color: colorScheme.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          title!,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            color: colorScheme.onSurface,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    Text(
                      message,
                      style: TextStyle(
                        color: colorScheme.onSurface.withValues(alpha: 0.65),
                        fontSize: 14,
                        height: 1.3,
                      ),
                    ),
                    if (action != null && onAction != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: OngakuPressable(
                          onTap: onAction,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              action!,
                              style: TextStyle(
                                color: colorScheme.primary,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
