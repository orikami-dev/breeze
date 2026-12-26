/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/import/playlist_sources.dart' show ImportError;
import 'package:musify/ongaku/l10n/transfert_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/transfert/transfer_apps.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';
import 'package:musify/ongaku/transfert/transfer_queue.dart';
import 'package:musify/ongaku/transfert/transfer_service.dart';
import 'package:musify/ongaku/widgets/glass.dart';
import 'package:musify/services/router_service.dart';

/// Path of the import page, under Settings. A playlist link just copied
/// starts as it opens.
const ondeaTransferPath = '/settings/transfer';

/// The same page, opened to look at the imports (« Tout voir »): the
/// clipboard is left alone.
const ondeaTransferListPath = '$ondeaTransferPath?view=imports';

/// Opens a transferred playlist (from the card above the app, which sits
/// above the router's navigator, or from the assistant).
void openTransferredPlaylist(String playlistId) {
  unawaited(NavigationManager.router.push('/home/playlist/$playlistId'));
}

/// What a job is doing, in a few words.
String transferStatus(TransfertStrings s, TransferJob job) =>
    switch (job.stage) {
      TransferStage.waiting => s.waiting,
      TransferStage.resolving || TransferStage.reading => s.reading,
      TransferStage.matching => s.found(job.found, job.total),
      TransferStage.saving => s.saving,
      TransferStage.known => s.known,
      TransferStage.done =>
        job.update ? s.added(job.added) : s.done(job.found, job.total),
      TransferStage.failed => transferError(s, job),
      TransferStage.cancelled => s.cancelled,
    };

/// Why a job failed.
String transferError(TransfertStrings s, TransferJob job) {
  if (job.rateLimited && job.found == 0) return s.errRateLimited;
  final service = job.link.service;
  return switch (job.error) {
    ImportError.invalidLink => s.errLink,
    ImportError.notFound => s.errNotFound,
    ImportError.privateOrEmpty =>
      service == MusicService.tidal ||
              service == MusicService.amazonMusic ||
              service == MusicService.qobuz
          ? s.errUnreadable(service.label)
          : s.errPrivate,
    ImportError.badFile => s.errFile,
    ImportError.network || null => s.errNetwork,
  };
}

/// One import: cover or logo, name, status, progress and its actions.
/// Used by the card above the app and by the assistant; uses no tooltip,
/// since the card sits above the app's navigator (no overlay there).
class TransferJobTile extends StatefulWidget {
  const TransferJobTile({super.key, required this.job, required this.queue});

  final TransferJob job;
  final TransferQueue queue;

  @override
  State<TransferJobTile> createState() => _TransferJobTileState();
}

class _TransferJobTileState extends State<TransferJobTile> {
  bool _copied = false;

  Future<void> _copyMissing() async {
    await Clipboard.setData(ClipboardData(text: widget.job.missing.join('\n')));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final job = widget.job;
    final queue = widget.queue;
    final colorScheme = Theme.of(context).colorScheme;
    final failed = job.stage == TransferStage.failed;
    final busy = job.active && job.stage != TransferStage.waiting;
    final title = job.name ?? job.link.service.label;
    final status = transferStatus(s, job);

    final actions = <Widget>[
      if (job.stage == TransferStage.known) ...[
        _Action(
          label: s.update,
          onTap: () => queue.confirmUpdate(job),
          primary: true,
        ),
        _Action(label: s.ignore, onTap: () => queue.cancel(job)),
      ],
      if (job.stage == TransferStage.done && job.playlistId != null)
        _Action(
          label: s.open,
          primary: true,
          onTap: () => openTransferredPlaylist(job.playlistId!),
        ),
      if (job.stage == TransferStage.done && job.missing.isNotEmpty && _copied)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Text(
            s.missingCopied,
            style: TextStyle(
              fontSize: 13,
              color: colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
        )
      else if (job.stage == TransferStage.done && job.missing.isNotEmpty)
        _Action(label: s.copyMissing(job.missing.length), onTap: _copyMissing),
      if (failed)
        _Action(label: s.retry, onTap: () => queue.retry(job), primary: true),
    ];

    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _JobArtwork(job: job),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Semantics(
                        liveRegion: busy,
                        child: Text(
                          status,
                          maxLines: failed ? 4 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.25,
                            color: failed
                                ? colorScheme.error
                                : colorScheme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // A playlist imported before has its own two buttons.
                if (job.active)
                  _RoundIcon(
                    icon: Icons.close_rounded,
                    label: s.cancel,
                    onTap: () => queue.cancel(job),
                  )
                else if (job.stage != TransferStage.known)
                  _RoundIcon(
                    icon: Icons.close_rounded,
                    label: s.close,
                    onTap: () => queue.dismiss(job),
                  ),
              ],
            ),
            if (busy) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: job.progress,
                  minHeight: 4,
                  backgroundColor: colorScheme.onSurface.withValues(
                    alpha: 0.08,
                  ),
                ),
              ),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 44),
                child: Wrap(spacing: 4, runSpacing: 0, children: actions),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _JobArtwork extends StatelessWidget {
  const _JobArtwork({required this.job});

  final TransferJob job;

  @override
  Widget build(BuildContext context) {
    final logo = ServiceLogo(job.link.service, size: 40);
    final image = job.image;
    if (image == null || !image.startsWith('https://')) return logo;
    return SizedBox.square(
      dimension: 44,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(9),
            child: Image.network(
              image,
              width: 40,
              height: 40,
              cacheWidth: 120,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => logo,
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: ServiceLogo(job.link.service, size: 18),
          ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        foregroundColor: primary
            ? colorScheme.primary
            : colorScheme.onSurface.withValues(alpha: 0.7),
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Text(label),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox.square(
          dimension: 40,
          child: Center(
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colorScheme.onSurface.withValues(alpha: 0.08),
              ),
              child: Icon(
                icon,
                size: 16,
                color: colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Puts the transfer's progress card above the whole app, so it stays in
/// sight while the listener goes back to share the next playlist. Wraps
/// the app in `MaterialApp.builder`; starts listening to shares.
class OndeaTransferHost extends StatefulWidget {
  const OndeaTransferHost({super.key, required this.child, this.transfer});

  final Widget child;

  /// The transfer to show (tests); [OndeaTransfer.instance] by default.
  final OndeaTransfer? transfer;

  @override
  State<OndeaTransferHost> createState() => _OndeaTransferHostState();
}

class _OndeaTransferHostState extends State<OndeaTransferHost> {
  late final OndeaTransfer _transfer =
      widget.transfer ?? OndeaTransfer.instance;
  late final Listenable _changes = Listenable.merge([
    _transfer.queue,
    _transfer.offer,
    _transfer.assistantOpen,
  ]);
  bool _expanded = true;
  int _jobCount = 0;
  Timer? _collapse;

  static const _stayOpen = Duration(seconds: 6);

  @override
  void initState() {
    super.initState();
    _transfer.start();
    _jobCount = _transfer.queue.jobs.length;
    _transfer.queue.addListener(_onQueue);
    _transfer.offer.addListener(_onOffer);
    _transfer.shared.addListener(_open);
  }

  @override
  void dispose() {
    _collapse?.cancel();
    _transfer.queue.removeListener(_onQueue);
    _transfer.offer.removeListener(_onOffer);
    _transfer.shared.removeListener(_open);
    super.dispose();
  }

  void _onQueue() {
    final count = _transfer.queue.jobs.length;
    // A new playlist shared: show the card open again.
    if (count > _jobCount) _open();
    _jobCount = count;
  }

  void _onOffer() {
    if (_transfer.offer.value != null) _open();
  }

  void _open() {
    if (!_expanded && mounted) setState(() => _expanded = true);
    _scheduleCollapse();
  }

  void _scheduleCollapse() {
    _collapse?.cancel();
    _collapse = Timer(_stayOpen, () {
      final waitingForAnswer =
          _transfer.offer.value != null ||
          _transfer.queue.jobs.any((j) => j.stage == TransferStage.known);
      if (mounted && !waitingForAnswer) setState(() => _expanded = false);
    });
  }

  void _toggle() {
    setState(() => _expanded = !_expanded);
    if (_expanded) _scheduleCollapse();
  }

  void _close() {
    _collapse?.cancel();
    _transfer.queue.clearFinished();
    _transfer.offer.value = null;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ListenableBuilder(
            listenable: _changes,
            builder: (context, _) {
              final queue = _transfer.queue;
              final visible =
                  _transfer.assistantOpen.value == 0 &&
                  (queue.jobs.isNotEmpty || _transfer.offer.value != null);
              return AnimatedSwitcher(
                duration: OngakuMotion.medium,
                switchInCurve: OngakuMotion.curve,
                switchOutCurve: OngakuMotion.curveIn,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, -0.4),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: visible
                    ? _TransferCard(
                        key: const ValueKey('ondea-transfer-card'),
                        transfer: _transfer,
                        expanded: _expanded,
                        onToggle: _toggle,
                        onClose: _close,
                        onInteract: _scheduleCollapse,
                      )
                    : const SizedBox.shrink(),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TransferCard extends StatelessWidget {
  const _TransferCard({
    super.key,
    required this.transfer,
    required this.expanded,
    required this.onToggle,
    required this.onClose,
    required this.onInteract,
  });

  final OndeaTransfer transfer;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onClose;
  final VoidCallback onInteract;

  static const _maxShown = 3;

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final queue = transfer.queue;
    final jobs = queue.jobs;
    final running = jobs.where((j) => j.active).toList();
    final current = running
        .where((j) => j.stage != TransferStage.waiting)
        .firstOrNull;
    final doneCount = jobs.where((j) => j.stage == TransferStage.done).length;
    final asking = jobs.any((j) => j.stage == TransferStage.known);
    final offer = transfer.offer.value;
    final summary = running.isNotEmpty
        ? s.running(running.length)
        : asking || offer != null
        ? s.known
        : s.finished(doneCount);
    final counts = current != null && current.stage == TransferStage.matching
        ? ' · ${current.searched}/${current.total}'
        : '';
    // The most useful ones: running and waiting for an answer first.
    final shown = [
      ...jobs.where((j) => j.active || j.stage == TransferStage.known),
      ...jobs.reversed.where(
        (j) => !j.active && j.stage != TransferStage.known,
      ),
    ].take(_maxShown).toList();
    final hidden = jobs.length - shown.length;

    Widget header() => Semantics(
      button: true,
      label: expanded ? s.collapse : s.expand,
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 22,
                child: running.isNotEmpty
                    ? CircularProgressIndicator(
                        value: current?.progress,
                        strokeWidth: 2.5,
                        backgroundColor: colorScheme.onSurface.withValues(
                          alpha: 0.1,
                        ),
                      )
                    : Icon(
                        asking || offer != null
                            ? Icons.help_outline_rounded
                            : Icons.check_circle_rounded,
                        size: 22,
                        color: colorScheme.primary,
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  expanded ? s.cardTitle : '$summary$counts',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              if (expanded)
                TextButton(
                  onPressed: () => unawaited(
                    NavigationManager.router.push(ondeaTransferListPath),
                  ),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(s.seeAll),
                ),
              Icon(
                expanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                color: colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            ],
          ),
        ),
      ),
    );

    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Listener(
              onPointerDown: (_) => onInteract(),
              child: GlassSurface(
                borderRadius: 22,
                child: Material(
                  type: MaterialType.transparency,
                  child: AnimatedSize(
                    duration: OngakuMotion.medium,
                    curve: OngakuMotion.curve,
                    alignment: Alignment.topCenter,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header(),
                        if (expanded)
                          ConstrainedBox(
                            // Never more than half the screen: the rest
                            // of the list is on the assistant page.
                            constraints: BoxConstraints(
                              maxHeight:
                                  MediaQuery.sizeOf(context).height * 0.5,
                            ),
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(14, 0, 6, 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (offer != null)
                                    _OfferRow(transfer: transfer, link: offer),
                                  for (final job in shown)
                                    TransferJobTile(
                                      key: ValueKey(job.id),
                                      job: job,
                                      queue: queue,
                                    ),
                                  if (hidden > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        left: 52,
                                        bottom: 4,
                                      ),
                                      child: Text(
                                        '+$hidden',
                                        style: TextStyle(
                                          color: colorScheme.onSurface
                                              .withValues(alpha: 0.5),
                                        ),
                                      ),
                                    ),
                                  if (running.isEmpty &&
                                      !asking &&
                                      offer == null)
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton(
                                        onPressed: onClose,
                                        child: Text(s.close),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Importer toute la playlist ?" for a YouTube song shared from a
/// playlist.
class _OfferRow extends StatelessWidget {
  const _OfferRow({required this.transfer, required this.link});

  final OndeaTransfer transfer;
  final PlaylistLink link;

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ServiceLogo(link.service, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.offerTitle,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      s.offerBody,
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 44, top: 4),
            child: Wrap(
              spacing: 4,
              children: [
                _Action(
                  label: s.importAction,
                  primary: true,
                  onTap: () =>
                      transfer.submit(link, origin: TransferOrigin.share),
                ),
                _Action(
                  label: s.noThanks,
                  onTap: () => transfer.offer.value = null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
