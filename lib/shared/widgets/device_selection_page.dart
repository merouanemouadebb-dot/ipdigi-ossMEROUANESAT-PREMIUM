import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/device_mode_provider.dart';
import '../../core/config/platform_info.dart';

const _gold = Color(0xFFD4AF37);

class DeviceSelectionPage extends ConsumerStatefulWidget {
  const DeviceSelectionPage({super.key});

  @override
  ConsumerState<DeviceSelectionPage> createState() =>
      _DeviceSelectionPageState();
}

class _DeviceSelectionPageState
    extends ConsumerState<DeviceSelectionPage> {
  bool _saving = false;
  String? _error;
  final _mobileFocus = FocusNode(debugLabel: 'device-mobile');
  final _tvFocus = FocusNode(debugLabel: 'device-tv');
  bool _chooserVisible = true;
  late DeviceMode _highlighted = PlatformInfo.isTv
      ? DeviceMode.tv : DeviceMode.mobile;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_deviceKeys);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _saving) return;
      (_highlighted == DeviceMode.tv ? _tvFocus : _mobileFocus)
          .requestFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chooserVisible = TickerMode.of(context);
  }

  // This handler exists only while the device chooser is mounted. It also
  // recovers from a missing primary focus after the splash screen.
  KeyEventResult _deviceKeys(KeyEvent event) {
    if (!mounted || _mobileFocus.context == null ||
        !_chooserVisible) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final previous = key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowUp;
    final next = key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown;
    final ok = key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA ||
        key == LogicalKeyboardKey.space;
    if (!previous && !next && !ok) return KeyEventResult.ignored;
    if (_saving) return KeyEventResult.handled;
    if (previous || next) {
      _highlighted = previous ? DeviceMode.mobile : DeviceMode.tv;
      (_highlighted == DeviceMode.tv ? _tvFocus : _mobileFocus)
          .requestFocus();
    } else if (event is KeyDownEvent) {
      _select(_highlighted);
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_deviceKeys);
    _mobileFocus.dispose();
    _tvFocus.dispose();
    super.dispose();
  }

  Future<void> _select(DeviceMode mode) async {
    if (_saving) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await ref.read(deviceModeProvider.notifier).setMode(mode);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Unable to save. Please try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Widget _card({
    required DeviceMode mode,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool autofocus,
  }) {
    return SizedBox(
      width: 240,
      height: 155,
      child: FocusableActionDetector(
        focusNode: mode == DeviceMode.tv ? _tvFocus : _mobileFocus,
        autofocus: autofocus,
        onFocusChange: (focused) {
          if (focused) _highlighted = mode;
        },
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.select):
              ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.enter):
              ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.gameButtonA):
              ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _select(mode);
              return null;
            },
          ),
        },
        child: Builder(
          builder: (context) => _DeviceCard(
            icon: icon,
            title: title,
            subtitle: subtitle,
            onTap: () => _select(mode),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF080808),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'MEROUANESAT',
                    style: TextStyle(
                      color: _gold,
                      fontSize: 36,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2,
                    ),
                  ),
                ),
                const Text(
                  'PREMIUM',
                  style: TextStyle(
                    color: _gold,
                    fontSize: 18,
                    letterSpacing: 8,
                  ),
                ),
                const SizedBox(height: 28),
                const Text(
                  'CHOOSE YOUR DEVICE',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 24),
                FocusTraversalGroup(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 20,
                    runSpacing: 20,
                    children: [
                      _card(
                        mode: DeviceMode.mobile,
                        icon: Icons.smartphone_rounded,
                        title: 'MOBILE',
                        subtitle: 'Touch control',
                        autofocus: !PlatformInfo.isTv,
                      ),
                      _card(
                        mode: DeviceMode.tv,
                        icon: Icons.tv_rounded,
                        title: 'ANDROID TV',
                        subtitle: 'Remote control',
                        autofocus: PlatformInfo.isTv,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                if (_saving)
                  const CircularProgressIndicator(color: _gold)
                else
                  Text(
                    _error ?? 'Your choice will be saved',
                    style: TextStyle(
                      color: _error == null
                          ? Colors.white54
                          : Colors.redAccent,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _DeviceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final focused = Focus.of(context).hasFocus;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: focused
              ? const Color(0xFF302510)
              : const Color(0xFF151515),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: focused ? _gold : const Color(0xFF60502D),
            width: focused ? 3 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: _gold, size: 48),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white54),
            ),
          ],
        ),
      ),
    );
  }
}
