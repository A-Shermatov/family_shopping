import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_error.dart';
import '../theme/app_theme.dart';

/// A list that loads page by page: what is loaded so far and whether there is more.
class PagedState<T> {
  const PagedState({this.items = const [], this.hasMore = true, this.loading = false, this.loaded = false, this.error, this.meta});

  final List<T> items;
  final bool hasMore;
  final bool loading;

  /// The first page has arrived.
  final bool loaded;
  final Object? error;

  /// What the first page told besides its rows (totals and the like).
  final Object? meta;

  PagedState<T> copyWith({List<T>? items, bool? hasMore, bool? loading, bool? loaded, Object? error, bool clearError = false, Object? meta}) =>
      PagedState(
        items: items ?? this.items,
        hasMore: hasMore ?? this.hasMore,
        loading: loading ?? this.loading,
        loaded: loaded ?? this.loaded,
        error: clearError ? null : (error ?? this.error),
        meta: meta ?? this.meta,
      );
}

/// One page from the server: its rows, where the next one starts (null — this was the last) and extras.
class PageResult<T> {
  const PageResult(this.items, this.next, {this.meta});

  final List<T> items;
  final Object? next;
  final Object? meta;
}

/// Loads the first page on build and the next one on [loadMore] (the list's end came into view).
/// An invalidation starts over from the first page.
abstract class PagedNotifier<T, A> extends AutoDisposeFamilyNotifier<PagedState<T>, A> {
  Object? _next;
  bool _busy = false;
  int _generation = 0;

  Future<PageResult<T>> fetchPage(A arg, Object? next);

  @override
  PagedState<T> build(A arg) {
    _generation++;
    _next = null;
    _busy = false;
    Future.microtask(loadMore);
    return const PagedState(loading: true);
  }

  Future<void> loadMore() async {
    if (_busy || (state.loaded && !state.hasMore)) return;
    _busy = true;
    final generation = _generation;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final page = await fetchPage(arg, _next);
      if (generation != _generation) return;
      _next = page.next;
      state = PagedState(
        items: [...state.items, ...page.items],
        hasMore: page.next != null,
        loaded: true,
        meta: state.loaded ? state.meta : page.meta,
      );
    } catch (e) {
      if (generation == _generation) state = state.copyWith(loading: false, error: e);
    } finally {
      if (generation == _generation) _busy = false;
    }
  }

  /// Pull to refresh: from the first page again.
  Future<void> reload() async {
    _generation++;
    _next = null;
    _busy = false;
    state = const PagedState(loading: true);
    await loadMore();
  }
}

/// Put at the end of a list that loads page by page. When the end of the scroll comes near
/// (or the list is too short to scroll) it asks for the next page and shows a spinner meanwhile;
/// a failed page shows «Повторить».
class LoadMoreFooter extends StatefulWidget {
  const LoadMoreFooter({super.key, required this.hasMore, required this.loading, required this.onLoadMore, this.error});

  final bool hasMore;
  final bool loading;
  final Object? error;
  final VoidCallback onLoadMore;

  /// How close to the end (in pixels below the screen) the next page is asked for.
  static const threshold = 600.0;

  @override
  State<LoadMoreFooter> createState() => _LoadMoreFooterState();
}

class _LoadMoreFooterState extends State<LoadMoreFooter> {
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_check);
      _position = position?..addListener(_check);
    }
    _checkLater();
  }

  @override
  void didUpdateWidget(LoadMoreFooter old) {
    super.didUpdateWidget(old);
    _checkLater();
  }

  @override
  void dispose() {
    _position?.removeListener(_check);
    super.dispose();
  }

  void _checkLater() => WidgetsBinding.instance.addPostFrameCallback((_) => _check());

  void _check() {
    if (!mounted || !widget.hasMore || widget.loading || widget.error != null) return;
    if (_nearView()) widget.onLoadMore();
  }

  /// This footer is on screen or less than [LoadMoreFooter.threshold] below it.
  bool _nearView() {
    final box = context.findRenderObject();
    final p = _position;
    if (p == null) return true; // nothing scrolls: the next page right away
    if (box is! RenderBox || !box.attached || !box.hasSize || !p.hasContentDimensions) return false;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return true;
    // The scroll offset at which this footer's bottom edge reaches the bottom of the screen.
    final reveal = viewport.getOffsetToReveal(box, 1.0).offset;
    return p.pixels >= reveal - LoadMoreFooter.threshold;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (widget.error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Text(ApiError.from(widget.error!).message, textAlign: TextAlign.center, style: TextStyle(color: c.muted)),
            TextButton.icon(onPressed: widget.onLoadMore, icon: const Icon(Icons.refresh_rounded), label: const Text('Повторить')),
          ],
        ),
      );
    }
    if (!widget.hasMore) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))),
    );
  }
}
