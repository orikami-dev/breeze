/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/version.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/l10n/marque_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/maj/whats_new.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/url_launcher.dart';
import 'package:musify/widgets/shapes/four_sided_cookie_shape.dart';

/// Top of « À propos et aide » (Breeze 3.0.2, one page): Breeze's banner,
/// the version and what Breeze is in one line. The rows follow in their
/// groups, then [OngakuAboutCredits]. Nothing « bientôt »: a link not online
/// yet is left out.
class OngakuAboutHeader extends StatelessWidget {
  const OngakuAboutHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final marque = MarqueStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: appName,
          image: true,
          child: ExcludeSemantics(
            // Breeze 3.3 (Orikami): a TV shows the app's card, the one of
            // its home screen in this theme (scripts/make_tv_banner.py).
            child: BreezeTv.active.value
                ? ValueListenableBuilder<OngakuPalette>(
                    valueListenable: ongakuPalette,
                    builder: (context, palette, _) => _Banner(
                      'assets/icons/tv/${palette.name}.webp',
                      ratio: 16 / 9,
                      maxWidth: 320,
                    ),
                  )
                : const _Banner('assets/icons/ondea_banner.webp'),
          ),
        ),
        const SizedBox(height: 14),
        Center(child: _VersionChip()),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            marque.aboutTagline,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14, // one line on a 390 dp phone
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface.withValues(alpha: 0.85),
            ),
          ),
        ),
        const SizedBox(height: 26),
      ],
    );
  }
}

/// « Quoi de neuf »: this version's notes, in the glass sheet.
class OngakuWhatsNewRow extends StatelessWidget {
  const OngakuWhatsNewRow({super.key});

  @override
  Widget build(BuildContext context) {
    return OngakuSettingsRow(
      key: const ValueKey('about-whats-new'),
      title: MarqueStrings.of(context).aboutWhatsNew,
      icon: FluentIcons.sparkle_24_regular,
      onTap: () => showBreezeWhatsNew(context, ongakuVersion),
    );
  }
}

/// A row that opens a GitHub page (« Code source »...). It ends with the
/// « open » icon: it leaves the app.
class OngakuAboutLinkRow extends StatelessWidget {
  const OngakuAboutLinkRow({
    super.key,
    required this.title,
    required this.icon,
    required this.url,
  });

  final String title;
  final IconData icon;
  final String url;

  /// Tests: gets the address instead of the browser.
  @visibleForTesting
  static void Function(Uri url)? debugOpen;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return OngakuSettingsRow(
      title: title,
      icon: icon,
      trailing: Icon(
        FluentIcons.open_20_regular,
        size: 20,
        color: colorScheme.onSurface.withValues(alpha: 0.35),
      ),
      onTap: () => (debugOpen ?? launchURL)(Uri.parse(url)),
    );
  }
}

/// Bottom of « À propos et aide », under « Crédits »: Orikami's card, the
/// fork line, then Musify's banner and its author.
class OngakuAboutCredits extends StatelessWidget {
  const OngakuAboutCredits({super.key, required this.caption});

  /// « Crédits ».
  final String caption;

  @override
  Widget build(BuildContext context) {
    final strings = OngakuStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OngakuSettingsCaption(caption),
        OngakuCreditCard(
          leading: Text(
            'O',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: colorScheme.onPrimary,
            ),
          ),
          name: ongakuAuthor,
          role: strings.aboutOngakuRole,
          actions: const [
            OngakuCreditButton(
              icon: FluentIcons.code_24_filled,
              tooltip: 'GitHub',
              url: ongakuAuthorUrl,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            strings.aboutFork(appVersion),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 14,
              height: 1.35,
            ),
          ),
        ),
        const SizedBox(height: 22),
        const OngakuUpstreamHeader(),
        const OngakuUpstreamAuthorCard(),
        const SizedBox(height: 22),
      ],
    );
  }
}

/// « Crédits »: Musify's banner, above the card of its author.
class OngakuUpstreamHeader extends StatelessWidget {
  const OngakuUpstreamHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        GestureDetector(
          onTap: () => launchURL(Uri.parse(upstreamUrl)),
          child: const _Banner('assets/icons/musify_banner.webp'),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Musify's author, as in Musify's About page.
class OngakuUpstreamAuthorCard extends StatelessWidget {
  const OngakuUpstreamAuthorCard({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final initial = Text(
      'V',
      style: TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w800,
        color: colorScheme.onPrimary,
      ),
    );
    return OngakuCreditCard(
      leading: Image.network(
        'https://avatars.githubusercontent.com/u/79704324?v=4',
        width: 52,
        height: 52,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => initial,
      ),
      name: upstreamAuthor,
      role: OngakuStrings.of(context).aboutOriginalRole,
      actions: [
        const OngakuCreditButton(
          icon: FluentIcons.code_24_filled,
          tooltip: 'GitHub',
          url: 'https://github.com/gokadzev',
        ),
        OngakuCreditButton(
          icon: FluentIcons.globe_24_filled,
          // Breeze 3.0.3: « Site web » in French (it said Website).
          tooltip: OngakuStrings.of(context).website,
          url: 'https://gokadzev.github.io',
        ),
      ],
    );
  }
}

/// A 3:1 banner with rounded corners; at most 560 dp wide, centred (the
/// right pane of an open foldable).
class _Banner extends StatelessWidget {
  const _Banner(this.asset, {this.ratio = 3, this.maxWidth = 560});

  final String asset;
  final double ratio;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: AspectRatio(
            aspectRatio: ratio,
            child: Image.asset(asset, fit: BoxFit.cover),
          ),
        ),
      ),
    );
  }
}

class _VersionChip extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Text(
        'v$ongakuVersion',
        style: TextStyle(
          color: colorScheme.onSecondaryContainer,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

/// A person credited in « À propos et aide », with square link buttons.
class OngakuCreditCard extends StatelessWidget {
  const OngakuCreditCard({
    super.key,
    required this.leading,
    required this.name,
    required this.role,
    this.actions = const [],
  });

  final Widget leading;
  final String name;
  final String role;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                width: 52,
                height: 52,
                color: colorScheme.primary,
                alignment: Alignment.center,
                child: leading,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    role,
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            for (final action in actions) ...[const SizedBox(width: 8), action],
          ],
        ),
      ),
    );
  }
}

/// Square link button of a credit card; dimmed while [url] is not known.
class OngakuCreditButton extends StatelessWidget {
  const OngakuCreditButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.url,
  });

  final IconData icon;
  final String tooltip;
  final String? url;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final url = this.url;
    return Opacity(
      opacity: url == null ? 0.4 : 1,
      child: Material(
        color: colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: url == null ? null : () => launchURL(Uri.parse(url)),
          borderRadius: BorderRadius.circular(12),
          child: Tooltip(
            message: tooltip,
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              child: Icon(icon, size: 20, color: colorScheme.primary),
            ),
          ),
        ),
      ),
    );
  }
}

/// « Soutenir le projet »: Orikami first (once the page is online), then
/// Musify's creator.
class OngakuSponsorCards extends StatelessWidget {
  const OngakuSponsorCards({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = OngakuStrings.of(context);
    const sponsor = ongakuSponsorUrl;
    return Column(
      children: [
        // No « bientôt » card: Orikami's shows once the page is online.
        if (sponsor != null)
          _SponsorCard(
            name: ongakuAuthor,
            role: strings.aboutOngakuRole,
            url: sponsor,
          ),
        _SponsorCard(
          name: upstreamAuthor,
          role: strings.aboutOriginalRole,
          url: upstreamSponsorUrl,
        ),
      ],
    );
  }
}

class _SponsorCard extends StatelessWidget {
  const _SponsorCard({
    required this.name,
    required this.role,
    required this.url,
  });

  final String name;
  final String role;
  final String? url;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final url = this.url;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: colorScheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: url == null ? null : () => launchURL(Uri.parse(url)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              FourSidedCookieShape(
                size: 44,
                color: colorScheme.onPrimaryContainer.withValues(alpha: 0.14),
                child: Icon(
                  FluentIcons.drink_coffee_24_filled,
                  color: colorScheme.onPrimaryContainer,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        color: colorScheme.onPrimaryContainer,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      role,
                      style: TextStyle(
                        color: colorScheme.onPrimaryContainer.withValues(
                          alpha: 0.7,
                        ),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              if (url != null)
                Icon(
                  Icons.chevron_right_rounded,
                  color: colorScheme.onPrimaryContainer.withValues(alpha: 0.6),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
