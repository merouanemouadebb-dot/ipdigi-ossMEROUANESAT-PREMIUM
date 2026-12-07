// NOW_PLAYING_V8_NONBLOCKING
import 'package:flutter/material.dart';

class PlaybackPresenceSample {
  final String title, kind;
  const PlaybackPresenceSample(this.title, this.kind);
  String get key => '$kind:$title';
}

/// Temporarily disabled until a separate, explicit viewer opt-in is available.
/// Never display dialogs, take focus, or send viewing data from playback.
/// Keep the existing player-facing API so MPV and ExoPlayer remain unchanged.
class PlaybackPresenceSession {
  final BuildContext Function() context;
  final PlaybackPresenceSample? Function() sample;
  final VoidCallback restoreFocus;
  final shared = ValueNotifier<bool>(false);
  bool _closed = false;

  PlaybackPresenceSession({required this.context, required this.sample,
    required this.restoreFocus});

  void start() {}
  void suspend() {}

  void close() {
    if (_closed) return;
    _closed = true;
    shared.dispose();
  }
}

class PlaybackPresenceIndicator extends StatelessWidget {
  final PlaybackPresenceSession session;
  const PlaybackPresenceIndicator({super.key, required this.session});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
