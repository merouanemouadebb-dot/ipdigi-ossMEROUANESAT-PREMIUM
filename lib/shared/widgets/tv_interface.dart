import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/i18n.dart';
import '../../core/utils/nav_throttle.dart';
import '../../features/library/providers/library_provider.dart';
import '../../features/player/presentation/player_page.dart';
import '../../features/settings/providers/adult_filter_provider.dart';
import '../../features/sources/domain/media_item.dart';
import '../../features/sources/providers/sources_provider.dart';

const _gold = Color(0xFFD4AF37);
const _bg = Color(0xFF101014);
const _panel = Color(0xFF202028);

void _openItem(BuildContext context, MediaItem item) {
  if (item.kind == MediaKind.live) {
    context.pushOnce('/player', extra: PlayerArgs(
      item: item, isLive: true, startAt: Duration.zero,
    ));
  } else {
    final route = item.kind == MediaKind.series ? 'series' : 'movie';
    context.pushOnce('/$route/${Uri.encodeComponent(item.sourceId.toString())}/${Uri.encodeComponent(item.streamId.toString())}');
  }
}

int? _year(MediaItem i) => i.year ?? int.tryParse(
  RegExp(r'\((\d{4})\)').firstMatch(i.name)?.group(1) ?? '',
);

List<MediaItem> _recent(List<MediaItem> all, int limit) {
  final now = DateTime.now();
  final items = all.where((i) {
    final y = _year(i);
    return !isAdult(i) && (y == null || y <= now.year) &&
        (i.addedAt == null || !i.addedAt!.isAfter(now));
  }).toList();
  items.sort((a, b) {
    final date = (b.addedAt?.millisecondsSinceEpoch ?? 0)
        .compareTo(a.addedAt?.millisecondsSinceEpoch ?? 0);
    return date != 0 ? date : (_year(b) ?? 0).compareTo(_year(a) ?? 0);
  });
  final seen = <String>{};
  return items.where((i) => seen.add(
    '${i.displayName.toLowerCase().trim()}|${_year(i) ?? 0}',
  )).take(limit).toList();
}

class TvHomePage extends ConsumerWidget {
  const TvHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final movies = ref.watch(libraryItemsProvider(
      LibraryItemsArgs(kind: MediaKind.movie, sourceId: null),
    ));
    final series = ref.watch(libraryItemsProvider(
      LibraryItemsArgs(kind: MediaKind.series, sourceId: null),
    ));
    final m = _recent(movies.value ?? const <MediaItem>[], 6);
    final s = _recent(series.value ?? const <MediaItem>[], 6);
    final preview = <MediaItem>[
      for (var i = 0; i < math.max(m.length, s.length); i++) ...[
        if (i < m.length) m[i],
        if (i < s.length) s[i],
      ],
    ];
    final entries = <_TvEntry>[
      _TvEntry('live', 'TV', icon: Icons.live_tv_rounded, route: '/live'),
      _TvEntry('movies', 'FILMS', icon: Icons.movie_rounded, route: '/movies'),
      _TvEntry('series', 'SERIES', icon: Icons.tv_rounded, route: '/series'),
      _TvEntry('guide', 'TV Guide / EPG', icon: Icons.event_note, route: '/tv-live-guide'),
      _TvEntry('search', ref.tr('nav.search'), icon: Icons.search_rounded, route: '/search'),
      _TvEntry('favorites', ref.tr('nav.favorites'), icon: Icons.favorite_border, route: '/library'),
      _TvEntry('continue', ref.tr('nav.continueWatching'), icon: Icons.play_circle_outline, route: '/continue'),
      _TvEntry('history', ref.tr('nav.history'), icon: Icons.history, route: '/history'),
      _TvEntry('lists', ref.tr('nav.watchlists'), icon: Icons.playlist_play, route: '/watchlists'),
      _TvEntry('ratings', ref.tr('nav.myRatings'), icon: Icons.star_border, route: '/ratings'),
      _TvEntry('settings', ref.tr('nav.settings'), icon: Icons.settings, route: '/settings'),
      _TvEntry('profile', ref.tr('nav.profile'), icon: Icons.account_circle_outlined, route: '/profile'),
    ];
    return _TvSplit(
      title: 'MEROUANESAT PREMIUM', entries: entries,
      preview: preview, previewTitle: 'Latest movies & series',
      loading: preview.isEmpty && (movies.isLoading || series.isLoading),
      error: preview.isEmpty && (movies.hasError || series.hasError),
    );
  }
}

class TvBrowsePage extends ConsumerWidget {
  final MediaKind kind;
  const TvBrowsePage({super.key, required this.kind});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(libraryItemsProvider(
      LibraryItemsArgs(kind: kind, sourceId: null),
    ));
    final favorites = ref.watch(favoritesProvider).value ?? const <String>{};
    // libraryItemsProvider already applies the parental filter.
    final items = data.value ?? const <MediaItem>[];
    final groups = <String, List<MediaItem>>{};
    for (final i in items) {
      final name = i.categoryName?.trim() ?? '';
      final id = i.categoryId?.toString().trim() ?? '';
      // Never invent countries: use the actual source category, or its ID.
      final label = name.isNotEmpty ? name :
          (id.isNotEmpty && id != '0' ? 'Category $id' : 'Other');
      groups.putIfAbsent(label, () => <MediaItem>[]).add(i);
    }
    final title = kind == MediaKind.live ? 'LIVE TV' :
        kind == MediaKind.movie ? 'FILMS' : 'SERIES';
    final entries = <_TvEntry>[
      _TvEntry('all', 'All', items: items),
      _TvEntry('favorites', ref.tr('nav.favorites'), icon: Icons.favorite_border,
          items: items.where((i) => favorites.contains(i.id)).toList()),
      if (kind != MediaKind.live)
        _TvEntry('recent', ref.tr('vod.recentlyAdded'), items: _recent(items, 120)),
      for (final e in groups.entries)
        _TvEntry('category:${e.key}', e.key, items: e.value),
    ];
    return _TvSplit(
      title: title, entries: entries,
      live: kind == MediaKind.live,
      loading: items.isEmpty && data.isLoading,
      error: items.isEmpty && data.hasError,
    );
  }
}

class _TvEntry {
  final String id, label;
  final IconData? icon;
  final String? route;
  final List<MediaItem> items;
  const _TvEntry(this.id, this.label, {
    this.icon, this.route, this.items = const <MediaItem>[],
  });
}

class _TvSplit extends StatefulWidget {
  final String title;
  final List<_TvEntry> entries;
  final List<MediaItem>? preview;
  final String? previewTitle;
  final bool live, loading, error;
  const _TvSplit({required this.title, required this.entries,
    this.preview, this.previewTitle, this.live = false,
    this.loading = false, this.error = false});

  @override
  State<_TvSplit> createState() => _TvSplitState();
}

class _TvSplitState extends State<_TvSplit> {
  final _menu = FocusNode(debugLabel: 'tv-menu');
  final _grid = FocusNode(debugLabel: 'tv-grid');
  int _left = 0, _right = 0;
  int _columns = 3;
  bool get _home => widget.preview != null;
  List<MediaItem> get _items => widget.preview ?? widget.entries[_left].items;

  @override
  void didUpdateWidget(covariant _TvSplit oldWidget) {
    super.didUpdateWidget(oldWidget);
    final id = oldWidget.entries[_left.clamp(0, oldWidget.entries.length - 1).toInt()].id;
    final next = widget.entries.indexWhere((e) => e.id == id);
    _left = next < 0 ? 0 : next;
    _right = _right.clamp(0, math.max(0, _items.length - 1)).toInt();
    if (_items.isEmpty && _grid.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _menu.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _menu.dispose();
    _grid.dispose();
    super.dispose();
  }

  bool _ok(LogicalKeyboardKey key) => key == LogicalKeyboardKey.select ||
      key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.gameButtonA ||
      key == LogicalKeyboardKey.numpadEnter;

  bool _back(LogicalKeyboardKey key) => key == LogicalKeyboardKey.escape;

  void _choose(int index) {
    setState(() {
      _left = index;
      if (!_home) _right = 0;
    });
    final route = widget.entries[index].route;
    if (route != null) context.go(route);
  }

  void _shiftLeft(int index) {
    final next = index.clamp(0, widget.entries.length - 1).toInt();
    if (next == _left) return;
    setState(() {
      _left = next;
      if (!_home) _right = 0;
    });
  }

  KeyEventResult _menuKeys(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowUp) {
      _shiftLeft(_left - 1);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _shiftLeft(_left + 1);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      if (_items.isNotEmpty) _grid.requestFocus();
    } else if (!_home && (k == LogicalKeyboardKey.arrowLeft || _back(k))) {
      if (e is KeyDownEvent) context.go('/home');
    } else if (_ok(k)) {
      if (e is KeyDownEvent) _choose(_left);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  KeyEventResult _gridKeys(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (_items.isEmpty) { _menu.requestFocus(); return KeyEventResult.handled; }
    final k = e.logicalKey;
    final last = _items.length - 1;
    var next = _right;
    if (k == LogicalKeyboardKey.arrowLeft) {
      if (_right % _columns == 0) {
        _menu.requestFocus();
        return KeyEventResult.handled;
      }
      next--;
    } else if (k == LogicalKeyboardKey.arrowRight) {
      if (_right % _columns != _columns - 1 && _right < last) next++;
    } else if (k == LogicalKeyboardKey.arrowUp) {
      if (_right >= _columns) next -= _columns;
    } else if (k == LogicalKeyboardKey.arrowDown) {
      if ((_right ~/ _columns) < (last ~/ _columns)) {
        next = math.min(last, _right + _columns).toInt();
      }
    } else if (_ok(k)) {
      if (e is KeyDownEvent) _openItem(context, _items[_right]);
      return KeyEventResult.handled;
    } else if (!_home && _back(k)) {
      if (e is KeyDownEvent) context.go('/home');
      return KeyEventResult.handled;
    } else {
      return KeyEventResult.ignored;
    }
    if (next != _right) setState(() => _right = next);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  GestureDetector(
                    onTap: _home ? null : () => context.go('/home'),
                    child: Icon(_home ? Icons.play_circle_fill : Icons.arrow_back,
                        color: _gold, size: 28),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(widget.title, maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _gold, fontSize: 23,
                        fontWeight: FontWeight.w900))),
                ]),
                const SizedBox(height: 12),
                const Divider(color: Colors.white12, height: 1),
                const SizedBox(height: 12),
                Expanded(child: LayoutBuilder(builder: (context, box) {
                  final width = (box.maxWidth * .28).clamp(150.0, 300.0).toDouble();
                  return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(width: width, child: _buildMenu()),
                    const SizedBox(width: 16),
                    const VerticalDivider(width: 1, color: Colors.white12),
                    const SizedBox(width: 16),
                    Expanded(child: _buildContent()),
                  ]);
                })),
                const SizedBox(height: 6),
                Text(_home ? '↑ ↓ Menu     OK Open     → Posters' :
                    '↑ ↓ Categories     → Content     ← Categories     OK Open     BACK Home',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMenu() => Focus(
    focusNode: _menu, autofocus: true, descendantsAreFocusable: false,
    onFocusChange: (_) { if (mounted) setState(() {}); },
    onKeyEvent: _menuKeys,
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(_home ? 'MENU' : 'CATEGORIES', style: const TextStyle(
          color: Colors.white54, fontSize: 12, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Expanded(child: LayoutBuilder(builder: (context, box) {
        final count = math.max(1, (box.maxHeight / 48).floor()).toInt();
        final start = (_left ~/ count) * count;
        final visible = math.min(count, widget.entries.length - start).toInt();
        return ListView.builder(
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          itemExtent: 48, itemCount: visible,
          itemBuilder: (context, offset) {
            final index = start + offset;
            final item = widget.entries[index];
            final selected = index == _left;
            final focused = selected && _menu.hasFocus;
            return GestureDetector(
              onTap: () { _menu.requestFocus(); _choose(index); },
              child: Container(
                margin: const EdgeInsets.only(bottom: 5),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: focused ? _gold : selected ? const Color(0xFF504324) : _panel,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: focused ? _gold : Colors.transparent, width: 2),
                ),
                child: Row(children: [
                  if (item.icon != null) ...[
                    Icon(item.icon, color: focused ? Colors.black : _gold, size: 20),
                    const SizedBox(width: 8),
                  ],
                  Expanded(child: Text(item.label, maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: focused ? Colors.black : Colors.white,
                        fontWeight: FontWeight.w700, fontSize: 15))),
                  if (!_home) Text('${item.items.length}', style: TextStyle(
                      color: focused ? Colors.black87 : Colors.white60, fontSize: 11)),
                ]),
              ),
            );
          },
        );
      })),
      Text('${_left + 1} / ${widget.entries.length}',
          style: const TextStyle(color: Colors.white54, fontSize: 11)),
    ]),
  );

  Widget _buildContent() => Focus(
    focusNode: _grid, descendantsAreFocusable: false,
    canRequestFocus: _items.isNotEmpty,
    onFocusChange: (_) { if (mounted) setState(() {}); },
    onKeyEvent: _gridKeys,
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.previewTitle ?? '${widget.entries[_left].label}  ·  ${_items.length}',
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      Expanded(child: _items.isEmpty ? Center(child: widget.loading
          ? const CircularProgressIndicator(color: _gold)
          : Text(widget.error ? 'Unable to load content' : 'No content',
              style: const TextStyle(color: Colors.white70)))
          : LayoutBuilder(builder: (context, box) {
            const gap = 10.0;
            final columns = (box.maxWidth / (widget.live ? 155 : 135)).floor().clamp(1, 6).toInt();
            _columns = columns;
            final tileWidth = (box.maxWidth - (columns - 1) * gap) / columns;
            final desired = widget.live ? tileWidth * .72 : tileWidth * 1.38;
            final rows = math.max(1, ((box.maxHeight + gap) / (desired + gap)).floor()).toInt();
            final extent = math.min(desired, (box.maxHeight - (rows - 1) * gap) / rows).clamp(1.0, 1000.0).toDouble();
            final pageSize = rows * columns;
            final start = (_right ~/ pageSize) * pageSize;
            final count = math.min(pageSize, _items.length - start).toInt();
            return GridView.builder(
              cacheExtent: 0,
              addAutomaticKeepAlives: false,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns, mainAxisExtent: extent,
                crossAxisSpacing: gap, mainAxisSpacing: gap,
              ),
              itemCount: count,
              itemBuilder: (context, offset) {
                final index = start + offset;
                final item = _items[index];
                return _TvTile(key: ValueKey(item.id), item: item, live: widget.live,
                  selected: _grid.hasFocus && _right == index,
                  onTap: () {
                    setState(() => _right = index);
                    _grid.requestFocus();
                    _openItem(context, item);
                  });
              },
            );
          })),
      if (_items.isNotEmpty) Text('${_right + 1} / ${_items.length}',
          style: const TextStyle(color: Colors.white54, fontSize: 11)),
    ]),
  );
}

class _TvTile extends StatelessWidget {
  final MediaItem item;
  final bool live, selected;
  final VoidCallback onTap;
  const _TvTile({super.key, required this.item, required this.live,
    required this.selected, required this.onTap});

  String? _safeUrl(String? raw) {
    final url = raw?.trim();
    if (url == null || url.isEmpty) return null;
    if (isAdult(item) && url.toLowerCase().contains('image.tmdb.org')) return null;
    final uri = Uri.tryParse(url);
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') ? url : null;
  }

  Widget _image() {
    final logo = _safeUrl(item.logoUrl);
    final backdrop = _safeUrl(item.backdropUrl);
    final fallback = Center(child: Icon(live ? Icons.live_tv : Icons.movie_outlined,
        color: Colors.white54, size: 30));
    Widget load(String url, Widget error) => CachedNetworkImage(
      imageUrl: url, fit: live ? BoxFit.contain : BoxFit.cover,
      memCacheWidth: live ? 160 : 240,
      maxWidthDiskCache: live ? 240 : 360,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (_, _) => fallback, errorWidget: (_, _, _) => error,
    );
    if (logo != null) return load(logo, backdrop != null && backdrop != logo
        ? load(backdrop, fallback) : fallback);
    return backdrop == null ? fallback : load(backdrop, fallback);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _panel, borderRadius: BorderRadius.circular(10),
        border: Border.all(color: selected ? _gold : Colors.white12, width: selected ? 3 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: _image()),
        Container(color: selected ? _gold : const Color(0xFF18181E),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
          child: Text(item.displayName, maxLines: 1, overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(color: selected ? Colors.black : Colors.white,
                fontWeight: FontWeight.w700, fontSize: 12))),
      ]),
    ),
  );
}
