// NOW_PLAYING_V6_LOCAL_CONSENT
import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/activation/activation_service.dart';

class PlaybackPresenceSample {
  final String title, kind;
  const PlaybackPresenceSample(this.title, this.kind);
  String get key => '$kind:$title';
}

/// Optional, temporary presence, never a playback dependency.
/// Admin permission is necessary but is not a substitute for viewer consent.
class PlaybackPresenceSession {
  final BuildContext Function() context;
  final PlaybackPresenceSample? Function() sample;
  final VoidCallback restoreFocus;
  final _api = ActivationService();
  final shared = ValueNotifier<bool>(false);
  static Future<void> _wire = Future<void>.value();
  static PlaybackPresenceSession? _owner;
  Timer? _timer;
  bool _closed = false, _busy = false, _asked = false, _denied = false;
  bool _possiblyPublished = false;
  int _epoch = 0;
  final _elapsed = Stopwatch();
  final _clock = Stopwatch()..start();
  String? _key;
  int? _lastSentMs;

  PlaybackPresenceSession({required this.context, required this.sample,
    required this.restoreFocus});

  static Future<T> _queue<T>(Future<T> Function() action) {
    final next = _wire.then((_) => action());
    _wire = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  void start() {
    if (_closed || _timer != null) return;
    final previous = _owner;
    if (previous != null && previous != this) previous._deactivate();
    _owner = this;
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_tick());
    });
  }

  bool get _active => !_closed && _owner == this;
  PlaybackPresenceSample? _current() {
    if (!_active) return null;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return null;
    return sample();
  }

  Future<void> _tick() async {
    if (!_active || _denied) return;
    final current = _current();
    if (current == null) {
      if (_possiblyPublished || _elapsed.isRunning) suspend();
      return;
    }
    if (_key != current.key) {
      suspend();
      _key = current.key;
      _elapsed.reset();
    }
    if (shared.value && !_elapsed.isRunning) _elapsed.start();
    if (_busy) return;
    if (_lastSentMs != null && _clock.elapsedMilliseconds - _lastSentMs! < 15000) return;
    _busy = true;
    final epoch = _epoch;
    try {
      if (!_asked) {
        // Only a permission request, no title or content identifier.
        final permission = await _queue(() async {
          if (!_active || epoch != _epoch) return null;
          return _api.playbackPresence('permission');
        });
        if (!_active || epoch != _epoch || _current() == null) return;
        _lastSentMs = _clock.elapsedMilliseconds;
        if (permission?['allowed'] != true) {
          if (permission?['allowed'] == false) _denied = true;
          return;
        }
        final ctx = context();
        if (!ctx.mounted || ModalRoute.of(ctx)?.isCurrent != true) return;
        _asked = true;
        final accepted = await showDialog<bool>(
          context: ctx, barrierDismissible: true,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Partager la lecture en cours ?'),
            content: const Text('Avec votre accord, l’administrateur pourra voir '
              'le titre du contenu en cours, son type et la durée approximative '
              'de lecture pendant cette session, y compris les changements '
              'd’épisode. Aucun lien de lecture ni historique n’est envoyé. '
              'Le refus ne change pas votre abonnement. Vous pouvez arrêter '
              'le partage à tout moment en quittant le lecteur.'),
            actions: [
              TextButton(autofocus: true, onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Ne pas partager')),
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Partager cette session')),
            ],
          ),
        );
        if (!_active) return;
        restoreFocus();
        if (accepted != true) { _denied = true; return; }
        shared.value = true;
        _lastSentMs = null;
        // Recheck actual playback and server permission on the next tick.
        return;
      }
      if (!shared.value) return;
      _lastSentMs = _clock.elapsedMilliseconds;
      await _queue(() async {
        if (!_active || epoch != _epoch || !shared.value || _current()?.key != current.key) return;
        final permission = await _api.playbackPresence('permission');
        if (!_active || epoch != _epoch || !shared.value || _current()?.key != current.key) return;
        if (permission?['allowed'] == false) {
          _denied = true; shared.value = false; suspend(); return;
        }
        if (permission?['allowed'] != true) return;
        _possiblyPublished = true;
        final result = await _api.playbackPresence('update',
          title: current.title, kind: current.kind,
          elapsedSeconds: _elapsed.elapsed.inSeconds.clamp(0, 604800).toInt());
        if (!_active || epoch != _epoch) return;
        if (result?['allowed'] == false) {
          _denied = true; shared.value = false; suspend();
        }
      });
    } catch (_) {
      // No playback errors, URL logging, or retry storms.
    } finally { _busy = false; }
  }

  void suspend() {
    _epoch++;
    _elapsed.stop();
    _lastSentMs = null;
    if (!_possiblyPublished) return;
    _possiblyPublished = false;
    unawaited(_queue(() async { await _api.playbackPresence('clear'); }));
  }

  void _deactivate() {
    _timer?.cancel(); _timer = null;
    suspend();
    if (!_closed) shared.value = false;
    if (_owner == this) _owner = null;
  }

  void close() {
    if (_closed) return;
    _deactivate();
    _closed = true;
    shared.dispose();
    unawaited(_queue(() async { _api.closePresenceClient(); }));
  }
}

class PlaybackPresenceIndicator extends StatelessWidget {
  final PlaybackPresenceSession session;
  const PlaybackPresenceIndicator({super.key, required this.session});
  @override
  Widget build(BuildContext context) => Positioned(
    top: 8, left: 8,
    child: IgnorePointer(child: SafeArea(child: ValueListenableBuilder<bool>(
      valueListenable: session.shared,
      builder: (_, sharing, __) => !sharing ? const SizedBox.shrink() :
        const ColoredBox(color: Color(0xCC202020), child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text('Partage autorisé · Retour pour arrêter',
            style: TextStyle(color: Colors.white, fontSize: 12)),
        )),
    ))),
  );
}
