import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Crafted hero header (F19b): the brand gradient flows behind a large title
/// with icon actions. iOS "large title" grammar with PureFile's gradient.
class HeroHeader extends StatelessWidget {
  const HeroHeader({
    super.key,
    required this.title,
    required List<HeroAction> actions,
    this.leading,
  }) : _actions = actions; // ignore: prefer_initializing_formals

  final String title;
  final List<HeroAction> _actions;

  /// An optional control rendered before [_actions] that is NOT a plain icon
  /// button — e.g. the animated theme toggle (own tap feedback + morph). It
  /// inherits the header's white-on-gradient look from its caller.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: PfColors.heroGradient,
        boxShadow: [
          BoxShadow(
            color: PfColors.primaryLight.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 14, 18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.9,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.20),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.35),
                              width: 0.8,
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.shield_rounded,
                                  size: 10, color: Colors.white),
                              SizedBox(width: 4),
                              Text(
                                'OFFLINE',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              ?leading,
              for (final action in _actions)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: IconButton(
                    onPressed: () {
                      PfHaptics.tap();
                      action.onPressed();
                    },
                    tooltip: action.tooltip,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.18),
                      minimumSize: const Size(40, 40),
                      padding: const EdgeInsets.all(8),
                    ),
                    icon: Icon(action.icon, size: 20, color: Colors.white),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Descriptor so call sites don't build raw widgets per action.
class HeroAction {
  const HeroAction({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
}

/// Convenience so the header can live inside a CustomScrollView sliver.
class SliverHeroHeader extends SliverToBoxAdapter {
  SliverHeroHeader({
    super.key,
    required String title,
    required List<HeroAction> actions,
    Widget? leading,
  }) : super(
          child: HeroHeader(
              title: title, actions: actions, leading: leading),
        );
}

/// Unused-import guard for the analyzer on some Flutter versions.
typedef HeroHeaderWidget = HeroHeader;
