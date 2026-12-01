import 'core/activation/activation_gate.dart';
import 'core/config/device_mode_provider.dart';
import 'shared/widgets/device_selection_page.dart';
import 'premium_intro.dart';

import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_config.dart';
import 'core/config/platform_info.dart';
import 'core/utils/orientation_lock.dart';
import 'core/router/app_router.dart';
import 'core/shutdown/shutdown_coordinator.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'features/epg/providers/epg_provider.dart';
import 'features/sources/providers/sources_provider.dart';

class IplifeApp extends ConsumerStatefulWidget {
  const IplifeApp({super.key});

  @override
  ConsumerState<IplifeApp> createState() =>
      _IplifeAppState();
}

class _IplifeAppState extends ConsumerState<IplifeApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final isTablet =
            MediaQuery.of(context).size.shortestSide >= 600;

        OrientationLock.browsing(
          isTablet: isTablet || PlatformInfo.isTv,
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await ShutdownCoordinator.instance.runAll();
    return AppExitResponse.exit;
  }

  @override
  Widget build(BuildContext context) {

    ref.listen(deviceModeProvider, (previous, next) {
      final selected = next.asData?.value;
      if (selected == null) return;

      OrientationLock.tvInterface =
          selected == DeviceMode.tv;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final view = View.of(context);
        final logical =
            view.physicalSize / view.devicePixelRatio;

        OrientationLock.browsing(
          isTablet: logical.shortestSide >= 600,
        );
      });
    });

    final router = ref.watch(appRouterProvider);
    final isDark = ref.watch(themeProvider).value ?? true;

    ref.watch(sourceAutoRefreshProvider);
    ref.watch(epgProvider);
    ref.watch(epgAutoRefreshProvider);

    AppColors.setDark(isDark);

    return MaterialApp.router(
      title: AppConfig.I.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(isDark),
      routerConfig: router,
      builder: (context, child) {
        return PremiumIntro(
          child: Consumer(
            builder: (context, ref, _) {
              final mode = ref.watch(deviceModeProvider);

              return mode.when(
                loading: () => const Material(
                  color: Colors.black,
                  child: Center(
                    child: CircularProgressIndicator(
                      color: Color(0xFFD4AF37),
                    ),
                  ),
                ),
                error: (error, stack) => Material(
                  color: Colors.black,
                  child: Center(
                    child: ElevatedButton(
                      onPressed: () =>
                          ref.invalidate(deviceModeProvider),
                      child: const Text('Retry'),
                    ),
                  ),
                ),
                data: (selected) {
                  if (selected == null) {
                    return const DeviceSelectionPage();
                  }
                  return ActivationGate(isTv: selected == DeviceMode.tv, child: child ?? const SizedBox.shrink());
                },
              );
            },
          ),
        );
      },
    );
  }
}
