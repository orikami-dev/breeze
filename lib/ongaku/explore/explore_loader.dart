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
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/navigation/ondea_cache.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// Shows the content saved under [cacheKey] at once, then fetches a fresh
/// copy in the background when it is older than [freshFor] (never in
/// offline mode). [builder] gets `stale: true` when the refresh failed and
/// the saved copy is shown instead.
class ExploreLoader<T extends Object> extends StatefulWidget {
  const ExploreLoader({
    super.key,
    required this.cacheKey,
    required this.read,
    required this.fetch,
    required this.save,
    required this.isEmpty,
    required this.builder,
    required this.loading,
    required this.failed,
    this.freshFor = exploreFreshFor,
  });

  final String cacheKey;
  final T? Function(String key) read;
  final Future<T> Function() fetch;
  final Future<void> Function(String key, T data) save;
  final bool Function(T data) isEmpty;
  final Widget Function(BuildContext context, T data, bool stale) builder;
  final WidgetBuilder loading;
  final Widget Function(BuildContext context, VoidCallback retry) failed;
  final Duration freshFor;

  @override
  State<ExploreLoader<T>> createState() => _ExploreLoaderState<T>();
}

class _ExploreLoaderState<T extends Object> extends State<ExploreLoader<T>> {
  T? _data;
  bool _failed = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(ExploreLoader<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cacheKey != widget.cacheKey) {
      _data = null;
      _failed = false;
      _start();
    }
  }

  void _start() {
    _data = widget.read(widget.cacheKey);
    if (_data == null ||
        !OndeaCache.isFresh(widget.cacheKey, widget.freshFor)) {
      _load();
    }
  }

  /// Called from initState and didUpdateWidget (a build follows) or from
  /// a tap ([notify]).
  Future<void> _load({bool notify = false}) async {
    if (_loading) return;
    void update(VoidCallback change) =>
        notify && mounted ? setState(change) : change();
    if (offlineMode.value) {
      update(() => _failed = true);
      return;
    }
    final key = widget.cacheKey;
    update(() {
      _loading = true;
      _failed = false;
    });
    try {
      final fresh = await widget.fetch();
      if (!mounted || key != widget.cacheKey) return;
      if (widget.isEmpty(fresh)) {
        setState(() => _failed = _data == null);
        return;
      }
      setState(() => _data = fresh);
      await widget.save(key, fresh);
    } catch (_) {
      if (mounted && key == widget.cacheKey) setState(() => _failed = true);
    } finally {
      _loading = false;
    }
  }

  void _retry() => _load(notify: true);

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data != null) return widget.builder(context, data, _failed);
    if (_failed) return widget.failed(context, _retry);
    return widget.loading(context);
  }
}
