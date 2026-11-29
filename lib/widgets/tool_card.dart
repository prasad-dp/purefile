import 'package:flutter/material.dart';

import '../../core/theme.dart' show PfColors, PfHaptics, PfMotion;
import '../../core/tools.dart';

/// Home grid card for one tool (docs/design.md — icon chip spec).
/// F19 polish: press-scale animation (springs back on release), category
/// gradient ring on the icon chip, subtle tile sheen in dark mode.
class ToolCard extends StatefulWidget {
  const ToolCard({
    super.key,
    required this.tool,
    required this.onTap,
    this.isPinned = false,
    this.onTogglePin,
  });

  final PfTool tool;
  final VoidCallback onTap;
  final bool isPinned;
  final VoidCallback? onTogglePin;

  @override
  State<ToolCard> createState() => _ToolCardState();
}

class _ToolCardState extends State<ToolCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final color = widget.tool.category.color;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: PfMotion.fast,
        curve: PfMotion.ease,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: isDark
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFF1A222B),
                      const Color(0xFF13181F),
                    ],
                  )
                : null,
            color: isDark ? null : Colors.white,
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.black.withValues(alpha: 0.06),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: isDark
                    ? Colors.black.withValues(alpha: 0.3)
                    : const Color(0x0C0F172A),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              onTap: () {
                PfHaptics.tap();
                widget.onTap();
              },
              onLongPress: widget.onTogglePin != null
                  ? () {
                      PfHaptics.heavy();
                      widget.onTogglePin!();
                    }
                  : null,
              borderRadius: BorderRadius.circular(20),
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Icon plate with ambient glow
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                color.withValues(alpha: isDark ? 0.28 : 0.18),
                                color.withValues(alpha: isDark ? 0.10 : 0.06),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: color.withValues(alpha: isDark ? 0.35 : 0.24),
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: color.withValues(alpha: isDark ? 0.25 : 0.12),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Icon(widget.tool.icon, color: color, size: 23),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.tool.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    height: 1.2,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Flexible(
                                  child: Text(
                                    widget.tool.subtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.25,
                                      fontWeight: FontWeight.w400,
                                      color: scheme.onSurfaceVariant
                                          .withValues(alpha: 0.9),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Pin indicator
                  Positioned(
                    top: 10,
                    right: 10,
                    child: widget.isPinned
                        ? Tooltip(
                            message: 'Pinned to Quick Access',
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                PfHaptics.tap();
                                widget.onTogglePin?.call();
                              },
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? PfColors.primaryDark.withValues(alpha: 0.18)
                                      : PfColors.primaryLight.withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: isDark
                                        ? PfColors.primaryDark.withValues(alpha: 0.35)
                                        : PfColors.primaryLight.withValues(alpha: 0.25),
                                    width: 1,
                                  ),
                                ),
                                child: Icon(
                                  Icons.push_pin_rounded,
                                  size: 14,
                                  color: isDark
                                      ? PfColors.primaryDark
                                      : PfColors.primaryLight,
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
