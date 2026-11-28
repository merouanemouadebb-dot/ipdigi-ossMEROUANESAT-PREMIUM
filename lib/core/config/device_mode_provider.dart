import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../prefs/user_preferences.dart';
import 'platform_info.dart';

enum DeviceMode {
  mobile,
  tv,
}

class DeviceModeNotifier extends AsyncNotifier<DeviceMode?> {
  static const _key = 'device_mode';

  @override
  Future<DeviceMode?> build() async {
    final prefs = ref.read(userPreferencesProvider);
    final saved = await prefs.getString(_key);

    switch (saved) {
      case 'mobile':
        return DeviceMode.mobile;
      case 'tv':
        return DeviceMode.tv;
      default:
        return null;
    }
  }

  Future<void> setMode(DeviceMode mode) async {
    final prefs = ref.read(userPreferencesProvider);

    await prefs.setString(_key, mode.name);

    state = AsyncData(mode);
  }
}

final deviceModeProvider =
    AsyncNotifierProvider<DeviceModeNotifier, DeviceMode?>(
  DeviceModeNotifier.new,
);

final effectiveDeviceModeProvider = Provider<DeviceMode>((ref) {
  final selected = ref.watch(deviceModeProvider).value;

  return selected ??
      (PlatformInfo.isTv
          ? DeviceMode.tv
          : DeviceMode.mobile);
});
