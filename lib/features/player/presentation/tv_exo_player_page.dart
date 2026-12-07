part of 'player_page.dart';

/// Android TV only: use Media3 and a native SurfaceView, not an MPV texture.
class _TvExoPlayerPage extends ConsumerStatefulWidget {
  final PlayerArgs args;
  final ValueChanged<Duration> onFallback;
  const _TvExoPlayerPage({required this.args, required this.onFallback});

  @override
  ConsumerState<_TvExoPlayerPage> createState() => _TvExoPlayerPageState();
}

class _TvExoPlayerPageState extends ConsumerState<_TvExoPlayerPage>
    with WidgetsBindingObserver {
  static const _viewType = 'com.example.ipdigi/tv_exo';
  final FocusNode _remote = FocusNode(debugLabel: 'tv-exo-remote');
  // NOW_PLAYING_V6_LOCAL_CONSENT
  late final PlaybackPresenceSession _presence;
  late final HistoryNotifier _history;
  MethodChannel? _channel;
  Timer? _poller, _hide;
  bool _busy = false, _closing = false, _foreground = true;
  bool _controls = true, _buffering = true, _playing = false;
  bool _playWhenReady = true, _ended = false, _seekable = false;
  bool _opened = false;
  String? _error;
  int _selected = 2, _width = 0, _height = 0, _ticks = 0;
  Duration _position = Duration.zero, _duration = Duration.zero;
  bool get _live => widget.args.isLive;

  @override
  void initState() {
    super.initState();
    _history = ref.read(historyProvider.notifier);
    _presence = PlaybackPresenceSession(
      context: () => context,
      sample: () {
        if (!mounted || !_foreground || !_opened || _closing ||
            !_playing || _buffering || _ended || _error != null) return null;
        return PlaybackPresenceSample(widget.args.item.displayName,
          _live ? 'live' : widget.args.seriesQueue != null ? 'series' : 'movie');
      },
      restoreFocus: () { if (mounted && !_closing) _remote.requestFocus(); },
    )..start();
    _position = widget.args.startAt;
    TvPlaybackActivity.begin();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _remote.requestFocus();
    });
  }

  Future<void> _created(int id) async {
    if (!mounted || _closing) return;
    _channel = MethodChannel('$_viewType/$id');
    _remote.requestFocus();
    await _open();
    if (!mounted || _closing) return;
    _poller = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(_poll()));
    _showControls();
  }

  Future<void> _open() async {
    if (_closing || _channel == null) return;
    setState(() { _error = null; _buffering = true; _ended = false; });
    try {
      await _channel!.invokeMethod<void>('open', {
        'url': widget.args.item.streamUrl,
        'live': _live,
        'start': _live ? 0 : _position.inMilliseconds,
        'play': _foreground,
      });
      if (!mounted || _closing) return;
      _opened = true;
      if (!_foreground) await _channel?.invokeMethod<void>('pause');
    } catch (_) { _fail('Unable to open stream'); }
  }

  void _fail(String message) {
    if (!mounted || _closing) return;
    _hide?.cancel();
    setState(() { _error = message; _buffering = false; _controls = true; });
  }

  void _readStatus(Map<Object?, Object?> data) {
    final p = (data['position'] as num?)?.toInt() ?? 0;
    final d = (data['duration'] as num?)?.toInt() ?? 0;
    _position = Duration(milliseconds: p);
    _duration = Duration(milliseconds: d);
    _playing = data['playing'] == true;
    _playWhenReady = data['playWhenReady'] == true;
    _buffering = data['buffering'] == true;
    _ended = data['ended'] == true;
    _seekable = data['seekable'] == true;
    if ((_live || !_seekable) && (_selected == 1 || _selected == 3)) _selected = 2;
    _width = (data['width'] as num?)?.toInt() ?? 0;
    _height = (data['height'] as num?)?.toInt() ?? 0;
    final error = data['error'];
    if (error is String && error.isNotEmpty) _error = error;
  }

  Future<void> _poll() async {
    if (_busy || _closing || !mounted || !_opened || _channel == null) return;
    _busy = true;
    try {
      final data = await _channel!.invokeMapMethod<Object?, Object?>('status');
      if (!mounted || _closing || data == null) return;
      final oldBuffer = _buffering, oldError = _error, oldEnded = _ended;
      _readStatus(data);
      if (_error != null || _ended) _controls = true;
      if (_controls || oldBuffer != _buffering || oldError != _error || oldEnded != _ended) {
        setState(() {});
      }
      if (++_ticks % 10 == 0) _saveHistory();
    } catch (_) { _fail('Player connection lost'); }
    finally { _busy = false; }
  }

  void _saveHistory() {
    if (!_opened) return;
    if (_live) {
      _history.save(sourceId: widget.args.item.sourceId,
        contentId: widget.args.item.id, position: Duration.zero, duration: Duration.zero);
      return;
    }
    if (_duration <= Duration.zero) return;
    final q = widget.args.seriesQueue;
    _history.save(sourceId: widget.args.item.sourceId,
      contentId: widget.args.item.id,
      parentId: q == null ? null : MediaItem.makeId(q.seriesSourceId, q.seriesId),
      episodeLabel: q == null ? null : 'S${q.current.season}E${q.current.episode}',
      categoryName: widget.args.item.categoryName,
      position: _position, duration: _duration);
  }

  void _showControls() {
    if (!mounted || _closing) return;
    setState(() => _controls = true);
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 5), () {
      if (mounted && !_closing && _error == null && !_ended && _playing) {
        setState(() => _controls = false);
      }
    });
  }

  Future<void> _command(String name, [Map<String, Object>? args]) async {
    if (_closing || !_opened || _channel == null) return;
    try {
      await _channel!.invokeMethod<void>(name, args);
      if (mounted) await _poll();
    } catch (_) { _fail('Playback command failed'); }
  }

  Future<void> _leave({required bool fallback}) async {
    if (_closing) return;
    _closing = true;
    _presence.suspend();
    _hide?.cancel();
    try {
      final last = await _channel?.invokeMapMethod<Object?, Object?>('close');
      if (last != null) _readStatus(last);
    } catch (_) {
      // Never start a second decoder if native release could not be confirmed.
      if (fallback && _opened) {
        _closing = false;
        _fail('Close this player before trying again');
        return;
      }
    }
    _saveHistory();
    if (!mounted) return;
    if (fallback) {
      widget.onFallback(_live ? Duration.zero : _position);
    } else {
      if (context.canPop()) context.pop(); else context.go('/home');
    }
  }

  void _action(int index) {
    _showControls();
    switch (index) {
      case 0: unawaited(_leave(fallback: false)); break;
      case 1: if (!_live && _seekable) unawaited(_command('seek', {'offset': -10000})); break;
      case 2: unawaited(_command('toggle')); break;
      case 3: if (!_live && _seekable) unawaited(_command('seek', {'offset': 10000})); break;
      case 4: unawaited(_open()); break;
      case 5: unawaited(_leave(fallback: true)); break;
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) unawaited(_leave(fallback: false));
    } else if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      if (_controls && key == LogicalKeyboardKey.arrowDown && _error == null && !_ended) {
        setState(() => _controls = false); _hide?.cancel();
      } else { _showControls(); }
    } else if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
      final delta = key == LogicalKeyboardKey.arrowLeft ? -1 : 1;
      if (_controls) {
        var next = (_selected + delta).clamp(0, 5).toInt();
        if ((_live || !_seekable) && (next == 1 || next == 3)) next += delta;
        setState(() => _selected = next.clamp(0, 5).toInt());
        _showControls();
      } else if (!_live && _seekable) {
        unawaited(_command('seek', {'offset': delta * 10000}));
        _showControls();
      } else { _showControls(); }
    } else if (key == LogicalKeyboardKey.select || key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter || key == LogicalKeyboardKey.gameButtonA) {
      if (event is KeyDownEvent) {
        if (_controls) { _action(_selected); } else { _showControls(); }
      }
    } else if (key == LogicalKeyboardKey.mediaPlayPause || key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) { unawaited(_command('toggle')); _showControls(); }
    } else { return KeyEventResult.ignored; }
    return KeyEventResult.handled;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _presence.suspend();
    if (!_foreground && _opened && !_closing) unawaited(_command('pause'));
    if (_foreground && mounted && !_closing) _remote.requestFocus();
  }

  @override
  void dispose() {
    _presence.close();
    _poller?.cancel(); _hide?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (!_closing) _saveHistory();
    // The platform view owns the native player and releases it on disposal.
    // Also request release immediately when the activation gate removes us.
    if (!_closing && _channel != null) {
      unawaited(_channel!.invokeMethod<Object?>('close').then<void>((_) {}, onError: (Object _) {}));
    }
    TvPlaybackActivity.end();
    _remote.dispose();
    super.dispose();
  }

  Widget _nativeView() => PlatformViewLink(
    viewType: _viewType,
    surfaceFactory: (context, controller) => AndroidViewSurface(
      controller: controller as AndroidViewController,
      gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
      hitTestBehavior: PlatformViewHitTestBehavior.transparent,
    ),
    onCreatePlatformView: (params) {
      // Explicit hybrid composition: preserve the native SurfaceView path.
      final controller = PlatformViewsService.initExpensiveAndroidView(
        id: params.id, viewType: _viewType, layoutDirection: TextDirection.ltr,
      );
      controller.addOnPlatformViewCreatedListener(params.onPlatformViewCreated);
      controller.addOnPlatformViewCreatedListener(_created);
      unawaited(controller.create().catchError((Object _) { _fail('Unable to initialize Media3'); }));
      return controller;
    },
  );

  String _time(Duration value) {
    final s = value.inSeconds;
    return '${(s ~/ 3600).toString().padLeft(2, '0')}:${(s ~/ 60 % 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Widget _bar() {
    final labels = ['Back', '-10s', _playWhenReady && !_ended ? 'Pause' : 'Play', '+10s', 'Retry', 'MPV'];
    final progress = _duration > Duration.zero
        ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0).toDouble() : 0.0;
    return ColoredBox(color: const Color(0xDD101014), child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.args.item.displayName, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
        Text('ExoPlayer / Media3  ${_width > 0 && _height > 0 ? "${_width}x$_height" : ""}  ${_live ? "LIVE" : "${_time(_position)} / ${_time(_duration)}"}',
          style: const TextStyle(color: Colors.white70)),
        if (!_live) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: LinearProgressIndicator(value: progress, color: const Color(0xFFD4AF37))),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [for (var i = 0; i < labels.length; i++)
          if (!((_live || !_seekable) && (i == 1 || i == 3))) GestureDetector(
            onTap: () { setState(() => _selected = i); _remote.requestFocus(); _action(i); },
            child: Container(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(color: i == _selected ? const Color(0xFFD4AF37) : const Color(0xFF303039), borderRadius: BorderRadius.circular(8)),
              child: Text(labels[i], style: TextStyle(color: i == _selected ? Colors.black : Colors.white, fontWeight: FontWeight.bold)),
            ),
          ),
        ]),
        const SizedBox(height: 4),
        const Text('LEFT / RIGHT: select   OK: action   UP: controls   DOWN: hide', style: TextStyle(color: Colors.white60, fontSize: 12)),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: true,
    child: Scaffold(backgroundColor: Colors.black, body: Focus(
      focusNode: _remote, autofocus: true, descendantsAreFocusable: false, onKeyEvent: _key,
      child: Stack(fit: StackFit.expand, children: [
        _nativeView(),
        PlaybackPresenceIndicator(session: _presence),
        if (_buffering && _error == null) const Center(child: CircularProgressIndicator(color: Color(0xFFD4AF37))),
        if (_error != null || _ended) Center(child: ColoredBox(color: const Color(0xDD101014), child: Padding(
          padding: const EdgeInsets.all(20), child: Text(_error == null ? 'Playback ended' : 'Media3: $_error\nChoose Retry or MPV below.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18)),
        ))),
        if (_controls) Align(alignment: Alignment.bottomCenter, child: SafeArea(child: _bar())),
      ]),
    )),
  );
}
